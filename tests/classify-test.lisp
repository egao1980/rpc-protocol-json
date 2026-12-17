(in-package #:rpc-protocol-json/tests)

;;; 0.2.0 (#9): CLASSIFY-REQUEST, the one JSON-RPC 2.0 request check of the
;;; server transports. RESPONSE-RESULT and ENCODE-CONDITION-RESPONSE, the
;;; shared client / server helpers (rpc-backend-http#13).

(defun %error-of (wire)
  "(code message id) of the error response WIRE."
  (let* ((msg (rpc-protocol:decode-message wire))
         (err (gethash "error" msg)))
    (list (gethash "code" err) (gethash "message" err) (gethash "id" msg))))

(deftest-parametrize classify-request-errors
    ((text code id)
     :ids ("truncated" "scalar" "string" "null" "empty-batch" "no-version" "old-version"
           "method-number" "no-method" "id-object" "id-float")
     ("{\"jsonrpc\"" rpc-protocol:+parse-error+ :null)
     ("42" rpc-protocol:+invalid-request+ :null)
     ("\"ping\"" rpc-protocol:+invalid-request+ :null)
     ("null" rpc-protocol:+invalid-request+ :null)
     ("[]" rpc-protocol:+invalid-request+ :null)
     ("{\"method\":\"ping\",\"id\":1}" rpc-protocol:+invalid-request+ 1)
     ("{\"jsonrpc\":\"1.0\",\"method\":\"ping\",\"id\":1}" rpc-protocol:+invalid-request+ 1)
     ("{\"jsonrpc\":\"2.0\",\"method\":42,\"id\":1}" rpc-protocol:+invalid-request+ 1)
     ("{\"jsonrpc\":\"2.0\",\"id\":1}" rpc-protocol:+invalid-request+ 1)
     ("{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"id\":{}}" rpc-protocol:+invalid-request+ :null)
     ("{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"id\":1.5}" rpc-protocol:+invalid-request+ :null))
  (multiple-value-bind (kind value error-code) (rpc-protocol-json:classify-request text)
    (ok (eq :error kind) (format nil "~a: :ERROR, got ~s" text kind))
    (ok (eql code error-code) "the third value is the code")
    (when (stringp value)
      (destructuring-bind (wire-code message wire-id) (%error-of value)
        (ok (eql code wire-code) "the answer carries the code")
        (ok (stringp message))
        (ok (equal id wire-id) (format nil "id ~s, got ~s" id wire-id))))))

(deftest classify-request-request-and-notification
  (multiple-value-bind (kind msg)
      (rpc-protocol-json:classify-request "{\"jsonrpc\":\"2.0\",\"method\":\"sum\",\"params\":[1,2],\"id\":7}")
    (ok (eq :request kind))
    (ok (and (hash-table-p msg) (equal "sum" (gethash "method" msg)))))
  (multiple-value-bind (kind msg)
      (rpc-protocol-json:classify-request "{\"jsonrpc\":\"2.0\",\"method\":\"tick\"}")
    (ok (eq :notification kind))
    (ok (hash-table-p msg)))
  (ok (eq :request (rpc-protocol-json:classify-request
                    "{\"jsonrpc\":\"2.0\",\"method\":\"m\",\"id\":null}"))
      "a null id is still a request")
  (ok (eq :request (rpc-protocol-json:classify-request
                    "{\"jsonrpc\":\"2.0\",\"method\":\"m\",\"id\":\"a\"}"))))

(deftest classify-request-params-modes
  (let ((array "{\"jsonrpc\":\"2.0\",\"method\":\"ping\",\"params\":[1],\"id\":1}")
        (scalar "{\"jsonrpc\":\"2.0\",\"method\":\"echo\",\"params\":\"hi\",\"id\":1}"))
    (ok (eq :request (rpc-protocol-json:classify-request scalar))
        ":ANY (default): any value, as RPC-PROTOCOL:ENCODE-REQUEST sends it")
    (ok (eq :request (rpc-protocol-json:classify-request array :params :structured)))
    (multiple-value-bind (kind value code)
        (rpc-protocol-json:classify-request scalar :params :structured)
      (ok (eq :error kind) ":STRUCTURED: no scalar")
      (ok (eql rpc-protocol:+invalid-request+ code))
      (ok (eql 1 (third (%error-of value)))))
    (multiple-value-bind (kind value code)
        (rpc-protocol-json:classify-request array :params :object)
      (ok (eq :error kind) ":OBJECT: no array")
      (ok (eql rpc-protocol:+invalid-request+ code))
      (ok (eql 1 (third (%error-of value)))))))

(deftest classify-request-batch
  (let ((text "[{\"jsonrpc\":\"2.0\",\"method\":\"a\",\"id\":1},{\"jsonrpc\":\"2.0\",\"method\":\"b\"},42]"))
    (multiple-value-bind (kind items) (rpc-protocol-json:classify-request text)
      (ok (eq :batch kind))
      (ok (equal '(:request :notification :error) (mapcar #'first items)))
      (ok (hash-table-p (second (first items))))
      (ok (eql rpc-protocol:+invalid-request+ (first (%error-of (second (third items)))))))
    (multiple-value-bind (kind value code)
        (rpc-protocol-json:classify-request text :batch nil)
      (ok (eq :error kind) "no batches: one error")
      (ok (eql rpc-protocol:+invalid-request+ code))
      (ok (stringp value)))))

(deftest response-result-shapes
  (ok (eql 3 (rpc-protocol-json:response-result
              (rpc-protocol:decode-message "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":3}"))))
  (ok (eql 3 (rpc-protocol-json:response-result "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":3}"))
      "text is decoded first")
  (let ((c (handler-case (rpc-protocol-json:response-result
                          "{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32601,\"message\":\"nope\"}}")
             (rpc-protocol:rpc-error (c) c))))
    (ok (eql rpc-protocol:+method-not-found+ (rpc-protocol:rpc-error-code c)))
    (ok (equal "nope" (rpc-protocol:rpc-error-message c)))))

(deftest-parametrize response-result-bad-shapes
    ((text)
     :ids ("error-string" "array" "scalar" "no-result" "not-json" "nil")
     ("{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":\"boom\"}")
     ("[{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":3}]")
     ("42")
     ("{\"jsonrpc\":\"2.0\",\"id\":1}")
     ("{\"jsonrpc\"")
     (nil))
  (let ((c (handler-case (progn (rpc-protocol-json:response-result text) nil)
             (rpc-protocol:rpc-error (c) c)
             (error (c) c))))
    (ok (typep c 'rpc-protocol:rpc-error) (format nil "~s: RPC-ERROR, got ~s" text (type-of c)))
    (ok (and (typep c 'rpc-protocol:rpc-error)
             (eql rpc-protocol:+internal-error+ (rpc-protocol:rpc-error-code c))))))

(deftest encode-condition-response-hides-internal-text
  (let ((wire (rpc-protocol-json:encode-condition-response
               (make-condition 'simple-error :format-control "secret /etc/passwd"
                                             :format-arguments nil)
               :id 4)))
    (ok (equal (list rpc-protocol:+internal-error+ "internal error" 4) (%error-of wire))))
  (let ((wire (let ((rpc-protocol-json:*expose-internal-errors* t))
                (rpc-protocol-json:encode-condition-response
                 (make-condition 'simple-error :format-control "detail" :format-arguments nil)
                 :id 4))))
    (ok (equal "detail" (second (%error-of wire))) "the debug switch shows it"))
  (let ((wire (rpc-protocol-json:encode-condition-response
               (make-condition 'rpc-protocol:rpc-error :code -32001 :message "busy")
               :id "x")))
    (ok (equal (list -32001 "busy" "x") (%error-of wire)) "an RPC-ERROR keeps its code and text")))
