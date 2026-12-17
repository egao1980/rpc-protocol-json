;;;; rpc-protocol-json 0.2.0: the JSON-RPC 2.0 checks every transport shares
;;;; (#9, rpc-backend-http#13).
;;;;
;;;; (CLASSIFY-REQUEST text &key (batch t) (params :any)) → (values KIND VALUE CODE)
;;;;   TEXT: a request body or line, as a string. KIND and VALUE:
;;;;     :REQUEST       the request object (a hash table with "id")
;;;;     :NOTIFICATION  the object (no "id")
;;;;     :BATCH         a non-empty array, when BATCH is true: a list with one
;;;;                    (KIND VALUE) per element, KIND :REQUEST, :NOTIFICATION
;;;;                    or :ERROR (an element is checked like a lone request)
;;;;     :ERROR         the error response to send (a wire string); CODE, the
;;;;                    third value, is its code
;;;;   PARAMS: :ANY takes any "params" value (RPC-PROTOCOL:ENCODE-REQUEST sends
;;;;   any value), :STRUCTURED an object or an array (JSON-RPC 2.0 section
;;;;   4.2), :OBJECT an object (MCP).
;;;;   Errors: -32700 "parse error" (not JSON). -32600 "invalid request":
;;;;   not an object; an empty array; an array when BATCH is NIL; "jsonrpc"
;;;;   not "2.0"; "method" missing or not a string; "id" not a string, an
;;;;   integer or null; "params" not what PARAMS takes. The answer carries
;;;;   the request's id when that id is valid, else null (JSON-RPC 2.0
;;;;   section 5).
;;;;
;;;; (RESPONSE-RESULT message) → the "result" of a response. MESSAGE is the
;;;; decoded response or its text. An "error" object signals RPC-ERROR with
;;;; its code (else -32603), message and data. Anything else (not JSON, not
;;;; an object, an "error" that is not an object, no "result") signals
;;;; RPC-ERROR -32603 "invalid response": never a TYPE-ERROR.
;;;;
;;;; (ENCODE-CONDITION-RESPONSE condition &key id) → the error response for a
;;;; condition a method handler signalled: an RPC-ERROR keeps its code,
;;;; message and data; anything else is -32603 "internal error", its text
;;;; only when *EXPOSE-INTERNAL-ERRORS* is true (a debug switch: condition
;;;; texts carry pathnames and internal values).

(in-package #:rpc-protocol-json)

(defvar *expose-internal-errors* nil
  "True: ENCODE-CONDITION-RESPONSE sends the text of any condition (debugging only).")

(defun %error-answer (code message &optional id)
  (values :error (rpc-protocol:encode-error-response code message :id id) code))

(defun %valid-id-p (id)
  (typep id '(or string integer (eql :null))))

(defun %classify-object (msg params-mode)
  "(values KIND VALUE CODE) for one decoded value MSG (file header)."
  (flet ((invalid (message &optional id)
           (%error-answer rpc-protocol:+invalid-request+ message id)))
    (if (not (hash-table-p msg))
        (invalid "invalid request: not an object")
        (multiple-value-bind (id id-p) (gethash "id" msg)
          (let ((answer-id (and id-p (%valid-id-p id) id))
                (method (gethash "method" msg))
                (params (gethash "params" msg)))
            (cond
              ((and id-p (not (%valid-id-p id)))
               (invalid "invalid request: id must be a string, an integer or null"))
              ((not (equal "2.0" (gethash "jsonrpc" msg)))
               (invalid "invalid request: jsonrpc must be \"2.0\"" answer-id))
              ((not (stringp method))
               (invalid "invalid request: method must be a string" answer-id))
              ((not (case params-mode
                      (:any t)
                      (:structured (or (null params) (hash-table-p params)
                                       (and (vectorp params) (not (stringp params)))))
                      (:object (or (null params) (hash-table-p params)))))
               (invalid (if (eq params-mode :object)
                            "invalid request: params must be an object"
                            "invalid request: params must be an object or an array")
                        answer-id))
              (id-p (values :request msg nil))
              (t (values :notification msg nil))))))))

(defun classify-request (text &key (batch t) (params :any))
  "Check the JSON-RPC 2.0 request TEXT: (values KIND VALUE CODE) (file header of
classify.lisp)."
  (check-type params (member :any :structured :object))
  (let ((msg (handler-case (rpc-protocol:decode-message text)
               ;; any decoder failure is a parse error of the peer's text
               (error ()
                 (return-from classify-request
                   (%error-answer rpc-protocol:+parse-error+ "parse error"))))))
    (cond
      ((and (vectorp msg) (not (stringp msg)))
       (cond ((zerop (length msg))
              (%error-answer rpc-protocol:+invalid-request+ "invalid request: empty batch"))
             ((not batch)
              (%error-answer rpc-protocol:+invalid-request+
                             "invalid request: batch requests are not supported"))
             (t (values :batch
                        (map 'list (lambda (element)
                                     (multiple-value-bind (kind value)
                                         (%classify-object element params)
                                       (list kind value)))
                             msg)
                        nil))))
      (t (%classify-object msg params)))))

(defun %invalid-response (&optional detail)
  (error 'rpc-protocol:rpc-error
         :code rpc-protocol:+internal-error+
         :message (format nil "invalid response~@[: ~a~]" detail)))

(defun response-result (message)
  "The \"result\" of the JSON-RPC response MESSAGE (decoded, or its text); RPC-ERROR
for an error answer or any other shape (file header of classify.lisp)."
  (let ((msg (if (stringp message)
                 (handler-case (rpc-protocol:decode-message message)
                   (error () (%invalid-response "not JSON")))
                 message)))
    (unless (hash-table-p msg)
      (%invalid-response "not an object"))
    (multiple-value-bind (err err-p) (gethash "error" msg)
      (multiple-value-bind (result result-p) (gethash "result" msg)
        (cond
          ((and err-p (hash-table-p err))
           (let ((code (gethash "code" err))
                 (text (gethash "message" err)))
             (error 'rpc-protocol:rpc-error
                    :code (if (integerp code) code rpc-protocol:+internal-error+)
                    :message (and (stringp text) text)
                    :data (gethash "data" err))))
          (err-p (%invalid-response "error is not an object"))
          (result-p result)
          (t (%invalid-response "no result")))))))

(defun encode-condition-response (condition &key id)
  "The error response for CONDITION from a method handler (file header of
classify.lisp)."
  (if (typep condition 'rpc-protocol:rpc-error)
      (rpc-protocol:encode-error-response (rpc-protocol:rpc-error-code condition)
                                          (or (rpc-protocol:rpc-error-message condition)
                                              "rpc error")
                                          :id id
                                          :data (rpc-protocol:rpc-error-data condition))
      (rpc-protocol:encode-error-response
       rpc-protocol:+internal-error+
       (if *expose-internal-errors*
           (or (handler-case (princ-to-string condition) (error () nil)) (string (type-of condition)))
           "internal error")
       :id id)))
