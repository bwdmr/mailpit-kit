## README

#### Regenerate Openapi Specification
_run the command to lint the modified openapi.json_

```sh
nerdctl run --rm \
  -v "$PWD/Sources/MailpitKit/openapi.json:/openapi.json:ro" \
  -v "$PWD/Sources/MailpitKit/redocly.yaml:/redocly.yaml:ro" \
  node:22 \
  npx @redocly/cli lint /openapi.json \
    --config=/redocly.yaml
```



#### Regenerate Project Files
_using the build time generation based output results in the generated files to be present **only** in the build folder_
_run the command to generate files using the openapi generator plugin_

```sh
swift package plugin \
  --allow-writing-to-package-directory \
  generate-code-from-openapi
```



#### Reset Generation
_in any case the build process stops working reset it._

```sh
rm -rf .build 
rm -rf .swiftpm  
rm -rf ~/Library/Developer/Xcode/DerivedData/mailpit-kit-*
```
