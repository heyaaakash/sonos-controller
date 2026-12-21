## Change

Describe the user-visible change and why it helps.

## Validation

- [ ] `./scripts/test.sh` passes
- [ ] `./scripts/package.sh` passes if build or packaging changed
- [ ] UI screenshots regenerated with `./scripts/screenshots.sh` if UI appearance changed
- [ ] Android changes: `cd android && ./gradlew assembleDebug lintDebug testDebugUnitTest` passes
- [ ] Android UI screenshots updated when appropriate
- [ ] Live speaker checks are noted separately from unit tests
- [ ] No real household IPs, UUIDs, build outputs, or secrets are committed
