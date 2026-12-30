# Device acceptance card

Target iPhone 17, iOS 27.3.1, FlareStore Basic. Use a separate backup alarm. All rows start unverified. Save the build SHA, signed bundle ID, variant, expiry, settings, expected time, observed time and result with each trial. Do not share profile identifiers or private recordings.

| Trial | Expected evidence |
|---|---|
| Base launch | Launch twice, allow alarms, deny and restore access. A denied schedule remains visibly incomplete. |
| Quick alarm | In airplane mode lock the phone. Ring at +2 min. Press Stop and leave math incomplete. Observe the backup at +3 min, then solve. No more signals at +4 or +5. |
| Cancellation | Edit time, disable, re-enable and delete. No retired alert rings. Repeat with a second unrelated alarm scheduled. |
| Wake Up Check | Set 1 minute, allow notifications. Solve math. Acknowledge the prompt before the next minute. Repeat without acknowledgment and verify the new alert. |
| Snooze | Limit to one. Confirm the next alert moves and a second snooze is unavailable. |
| Recovery | Test background, forced termination, restart before unlock, Silent Mode, Focus, Low Power Mode and Bluetooth separately. Record actual delivery and missed alerts for each. |
| Mission sequence | Two rounds each of math and typing. Enter an incorrect answer, relaunch mid-round, then complete. Try each sensor task in daylight before relying on it. |
| Emergency Escape | Use photo or hard math, tap ten times and type the pledge. Repeat to see an extra pledge. No stale backup should ring. |
| Storage | Update in place and check alarms, history and photos. Test changing time zones and a daylight saving boundary. Fixed alerts may require editing after travel. |
| Widget | Verify the extension survives signing, reflects the next time and opens the alarm editor. Start and stop sleep to test the Live Activity. |
| Sleep | Deny the mic, then permit it. Record, interrupt and end. Play and delete the session. Confirm alarm priority and test low storage. |
| Daily readiness | Repeat critical locked tests three times. Run an overnight trial with an independent alarm. Fail readiness on missed delivery, stale retries or lost state. |

A simulator screenshot and an IPA checksum cannot establish any of these results.
