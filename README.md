# rpc-protocol-json

**JSON-RPC 2.0** codec for [`rpc-protocol`](https://github.com/egao1980/rpc-protocol).

`rpc-protocol` owns interaction modes (`:call-response`, `:notify`, `:call-stream`, …). This package owns `{jsonrpc:"2.0", method, params, id}` encode/decode.

```lisp
(asdf:load-system "rpc-protocol-json")  ; sets *rpc-codec*
(rpc-protocol:encode-request "sum" #(1 2) :id 7)
;; => "{\"jsonrpc\":\"2.0\",\"method\":\"sum\",\"params\":[1,2],\"id\":7}"
```

## Shared checks (0.2.0)

Server and client transports use these; none keeps its own copy.

```lisp
(rpc-protocol-json:classify-request body)            ; → :request msg | :notification msg | :batch items | :error wire code
(rpc-protocol-json:classify-request body :batch nil :params :object)  ; MCP: no batches, object params
;; :params :any (default) takes any value, :structured object or array (JSON-RPC 2.0 4.2)
(rpc-protocol-json:response-result reply)            ; → result, or RPC-ERROR (never TYPE-ERROR)
(rpc-protocol-json:encode-condition-response c :id 7) ; -32603 "internal error" unless *expose-internal-errors*
```

- `classify-request`: -32700 for text that is not JSON; -32600 for a non-object, an empty batch, `jsonrpc` not `"2.0"`, a non-string `method`, a bad `id` or `params`. The answer carries the id when it is valid.
- `response-result`: an `error` object → `rpc-error` with its code; any other bad shape → `rpc-error` -32603 "invalid response".

gRPC is [`rpc-protocol-grpc`](https://github.com/egao1980/rpc-protocol-grpc), not this codec. Do **not** wrap AG-UI in a JSON-RPC envelope.

## Changes

- 0.2.0: `classify-request`, `response-result`, `encode-condition-response`, `*expose-internal-errors*` (#9, rpc-backend-http#13).

## License

MIT
