(defpackage #:rpc-protocol-json
  (:use #:cl)
  (:nicknames #:stack-rpc-json)
  (:export #:jsonrpc-codec
           #:*jsonrpc-codec*
           #:use-jsonrpc-codec
           #:classify-request
           #:response-result
           #:encode-condition-response
           #:*expose-internal-errors*))

(in-package #:rpc-protocol-json)
