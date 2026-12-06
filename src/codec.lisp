(in-package #:rpc-protocol-json)

(defclass jsonrpc-codec (rpc-protocol:rpc-codec) ()
  (:documentation "JSON-RPC 2.0 (https://www.jsonrpc.org/specification)."))

(defvar *jsonrpc-codec* (make-instance 'jsonrpc-codec))

(defun use-jsonrpc-codec ()
  (setf rpc-protocol:*rpc-codec* *jsonrpc-codec*))

(defun %json (obj)
  (json-protocol:encode obj))

(defun %parse (string)
  (json-protocol:decode string))

(defun %id (id)
  "Wire value of a request/response ID: NIL (unknown) is JSON null, never
   false (JSON-RPC 2.0 §5, #7)."
  (if (null id) :null id))

(defun %object (&rest kvs)
  (let ((h (make-hash-table :test 'equal)))
    (loop for (k v) on kvs by #'cddr
          unless (or (null k) (eq v :omit))
            do (setf (gethash k h) v))
    h))

(defmethod rpc-protocol:encode-request-using-codec
    ((codec jsonrpc-codec) method params &key (id 1))
  (declare (ignore codec))
  (%json (%object "jsonrpc" "2.0"
                  "method" method
                  "params" (or params #())
                  "id" (%id id))))

(defmethod rpc-protocol:encode-notification-using-codec
    ((codec jsonrpc-codec) method params &key)
  (declare (ignore codec))
  (%json (%object "jsonrpc" "2.0"
                  "method" method
                  "params" (or params #()))))

(defmethod rpc-protocol:encode-response-using-codec
    ((codec jsonrpc-codec) result &key (id 1))
  (declare (ignore codec))
  (%json (%object "jsonrpc" "2.0" "result" result "id" (%id id))))

(defmethod rpc-protocol:encode-error-response-using-codec
    ((codec jsonrpc-codec) code message &key id data)
  (declare (ignore codec))
  (let ((err (%object "code" code "message" message)))
    (when data (setf (gethash "data" err) data))
    (%json (%object "jsonrpc" "2.0" "error" err "id" (%id id)))))

(defmethod rpc-protocol:decode-message-using-codec ((codec jsonrpc-codec) source)
  (declare (ignore codec))
  (%parse (if (stringp source) source (princ-to-string source))))

(use-jsonrpc-codec)
