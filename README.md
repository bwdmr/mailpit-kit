
#### Regenerate Openapi Specification

- run the command to lint the modified openapi.json

```sh
nerdctl run --rm \
  -v "$PWD/Sources/MailpitKit/openapi.json:/openapi.json:ro" \
  -v "$PWD/Sources/MailpitKit/redocly.yaml:/redocly.yaml:ro" \
  node:22 \
  npx @redocly/cli lint /openapi.json \
    --config=/redocly.yaml
```



