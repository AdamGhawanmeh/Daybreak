# Reference coverage

Baseline Alarmy iOS 26.45.0. Evidence comes from cached Swift types, protocol conformances, Objective-C selectors, symbol indexes and focused startup and scheduling traces. A type name alone does not establish release availability. User-facing matches require device comparison. No original binaries, disassembly, signing material or media belong in this repository.

| Reference behavior and evidence | Daybreak implementation | Remaining test or gap |
|---|---|---|
| AppDelegate, AlarmySceneDelegate, MainContainerViewController | SwiftUI tabs, ringing and mission lock restored from stored state | Onboarding and routing differ |
| EditAlarmFeature, QuickAlarmFeature | CRUD, weekday choices, sorting, skip, duplication and additive quick alarms | Memo and emoji options |
| AlarmService.reschedule, AlarmKitScheduler.scheduleNextAlarm | AlarmKit fixed alerts, 7 days registered ahead, unfinished days give way, local persistence | Travel, real system alarm limits, absence beyond 7 scheduled days |
| AlarmKitScheduler.cancelBackupAlarms, StopIntent | Separate signal IDs, ranked within a limit, with sparse reserves. Backups move back while the app is audibly ringing, refill otherwise and are cancelled on completion, with strays removed at every reconcile | Measure handoff after Stop and system constraints |
| BackgroundSession, KeepAliveSchedulePolicy | Silent playback within 12 hours of an alarm, with battery limits and an off switch. AlarmKit does not depend on it | Overnight battery use, audio interruptions, deferred sound swap |
| EditSnoozeFeature | Limits and replacement fixed alerts | System countdown Live Activity absent |
| Alarmy.MissionEntity, EditAlarmMissionFeature | Ordered tasks, individual rounds, math and memory levels and previews | Sensor calibration |
| MathMissionState, MathSymbolMissionView | Addition and multiplication | Operators, symbol mode and exact level curves |
| MGMissionViewController, TypingMissionView | Grid memory and phrase copying | Match difficulty curves and text catalogs |
| ShakeMissionFeature, WalkingMissionViewController, SquatMissionViewController | Motion threshold, five-step counter, vertical motion | Calibrate and measure false positives |
| BarcodeMissionViewController, PhotoMissionViewController | Local Vision decoding and feature prints | Camera orientation, low light and threshold tests |
| ImageRecognitionFeature | Household hunt with Vision labels | Label availability and recognition accuracy |
| WordbeatAudioController | On-device English recognition on a pulse | Timing tolerances, local speech assets, language support |
| EmergencyEscapeFeature | Eligible tasks, ten taps, typed pledges, monthly count | Exact escalation progression unverified |
| EditWakeUpCheckView | Local prompt, one-minute reply window and follow-up schedule | Reference timings, denied notifications |
| SoundPowerPackType | Optional in-app crescendo, alternate backup and spoken time/label | Weather speech, foreground audio contention, original volume curve |
| RingtoneRecordingManager | Bundled independent pulse and beacon alerts | Import and recording as ringtones |
| AlarmHistoryDomain.AlarmEvent | Local edit and completion history | Detailed ring analytics and trends |
| RealmSleepModeHistory, RealmSleepSample, RealmSnore | Per-minute sound levels and movement, quiet and restless estimate, night detail, 7/30 day trends | Snore classification, sleep stages, clip selection, estimate accuracy |
| BedtimeReminderActivityController | Daily reminders and three looping sounds | Reasks, timed mixes and more sounds |
| AlarmyWidget.QuickAlarmEntryProvider, SleepAnalysisProvider | Optional next alarm widget and editor link | App Group provisioning, sleep controls |
| SleepAnalysisLiveActivityWidget, AlarmKitLiveActivityWidget | Sleep timer Live Activity and Dynamic Island | Hardware, signing and countdown integration |
| EditWallpaperCollectionFeature | Dark theme and local photo background | Video backgrounds |
| HabitAlarmInfoProvider, EditRamadanAlarmTimeFeature | Weekday recurrence only | Confirm regional behavior and specialized rules |
| TodayWeatherViewModel, TimePressureContentType | Local clock and label only | Optional weather cache and location consent |
| WakeUpRoomData, MorningStoryNavigationController | No online dependency | Multiuser rooms and server-generated content require independent services |
| RealmDataStore, AppGroupManager | SQLite local state and optional shared snapshot | Restore/export, migration and signing identity tests |

The target is independent behavior parity. None of the rows are certified as identical to Alarmy.
