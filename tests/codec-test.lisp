(in-package #:rpc-protocol-json/tests)

(deftest encode-roundtrip-shape
  (let* ((req (rpc-protocol:encode-request "sum" #(1 2) :id 7))
         (msg (rpc-protocol:decode-message req)))
    (ok (equal "2.0" (gethash "jsonrpc" msg)))
    (ok (equal "sum" (gethash "method" msg)))
    (ok (= 7 (gethash "id" msg)))))

(deftest encode-false-is-json-boolean
  (let ((h (make-hash-table :test 'equal)))
    (setf (gethash "isError" h) nil)
    (let ((wire (rpc-protocol:encode-response h :id 1)))
      (ok (search "\"isError\":false" (remove #\space wire))))))

(deftest notification-has-no-id
  (let ((msg (rpc-protocol:decode-message
              (rpc-protocol:encode-notification "ping" nil))))
    (ok (null (gethash "id" msg)))
    (ok (equal "ping" (gethash "method" msg)))))

(deftest error-response
  (let ((msg (rpc-protocol:decode-message
              (rpc-protocol:encode-error-response
               rpc-protocol:+method-not-found+ "nope" :id 3))))
    (ok (hash-table-p (gethash "error" msg)))
    (ok (= rpc-protocol:+method-not-found+
           (gethash "code" (gethash "error" msg))))))

(defun %wire-id (wire)
  "The raw text after \"id\": in WIRE, up to the next , or }."
  (let* ((w (remove #\space wire))
         (start (+ (search "\"id\":" w) 5)))
    (subseq w start (position-if (lambda (c) (find c ",}")) w :start start))))

(deftest error-response-unknown-id-is-null
  "An unknown ID goes on the wire as null, never false (#7)."
  (ok (equal "null" (%wire-id (rpc-protocol:encode-error-response
                               rpc-protocol:+parse-error+ "parse error"))))
  (ok (equal "null" (%wire-id (rpc-protocol:encode-error-response
                               rpc-protocol:+invalid-request+ "bad" :id nil))))
  (ok (eq :null (gethash "id" (rpc-protocol:decode-message
                               (rpc-protocol:encode-error-response
                                rpc-protocol:+parse-error+ "parse error"))))))

(deftest error-response-known-ids-preserved
  (ok (equal "3" (%wire-id (rpc-protocol:encode-error-response
                            rpc-protocol:+method-not-found+ "nope" :id 3))))
  (ok (equal "\"abc\"" (%wire-id (rpc-protocol:encode-error-response
                                    rpc-protocol:+method-not-found+ "nope"
                                    :id "abc"))))
  (ok (equal "0" (%wire-id (rpc-protocol:encode-error-response
                            rpc-protocol:+internal-error+ "boom" :id 0)))))

(deftest response-and-request-nil-id-is-null
  (ok (equal "null" (%wire-id (rpc-protocol:encode-response 1 :id nil))))
  (ok (equal "\"r1\"" (%wire-id (rpc-protocol:encode-response 1 :id "r1"))))
  (ok (equal "null" (%wire-id (rpc-protocol:encode-request "m" nil :id nil)))))
