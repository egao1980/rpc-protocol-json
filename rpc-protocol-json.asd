(defsystem "rpc-protocol-json"
  :version "0.2.1"
  :description "JSON-RPC 2.0 codec for rpc-protocol"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("rpc-protocol" (:version "json-protocol" "0.22.0"))
  :properties (:cl-repo (:ci (:with ("dissect"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "codec")
               (:file "classify"))
  :in-order-to ((test-op (test-op "rpc-protocol-json/tests"))))

(defsystem "rpc-protocol-json/tests"
  :depends-on ("rpc-protocol-json" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "codec-test")
               (:file "classify-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
