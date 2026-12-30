# Reference coverage

Baseline Alarmy iOS 26.45.0. Evidence comes from cached Swift types, protocol conformances, Objective-C selectors, symbol indexes and focused startup and scheduling traces. A type name alone does not establish release availability. User-facing matches require device comparison. No original binaries, disassembly, signing material or media belong in this repository.

| Reference behavior and evidence | Daybreak implementation | Remaining test or gap |
|---|---|---|
| AppDelegate, AlarmySceneDelegate, MainContainerViewController | SwiftUI tabs, restore pending occurrence | Onboarding and routing differ |
| EditAlarmFeature, QuickAlarmFeature | CRUD, weekday choices, sorting, skip, duplication and additive quick alarms | Memo and emoji options |
| AlarmService.reschedule, AlarmKitScheduler.scheduleNextAlarm | AlarmKit fixed alerts, local persistence | Recurrence after unattended missed day, travel, system alarm limits |
| AlarmKitScheduler.cancelBackupAlarms, StopIntent | Separate signal IDs, finite backups and foreground replenishment | Measure handoff after Stop and system constraints |
| BackgroundSession, KeepAliveSchedulePolicy | OS alerts and foreground challenges | Does not depend on muted background playback. Check delivery when terminated |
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
| RealmSleepModeHistory, RealmSleepSample, RealmSnore | Session durations, 7/30 day trends, optional local audio, loud sample count | Snore classification, sleep estimates, clip selection |
| BedtimeReminderActivityController | Daily reminders and three looping sounds | Reasks, timed mixes and more sounds |
| AlarmyWidget.QuickAlarmEntryProvider, SleepAnalysisProvider | Optional next alarm widget and editor link | App Group provisioning, sleep controls |
| SleepAnalysisLiveActivityWidget, AlarmKitLiveActivityWidget | Sleep timer Live Activity and Dynamic Island | Hardware, signing and countdown integration |
| EditWallpaperCollectionFeature | Dark theme and local photo background | Video backgrounds |
| HabitAlarmInfoProvider, EditRamadanAlarmTimeFeature | Weekday recurrence only | Confirm regional behavior and specialized rules |
| TodayWeatherViewModel, TimePressureContentType | Local clock and label only | Optional weather cache and location consent |
| WakeUpRoomData, MorningStoryNavigationController | No online dependency | Multiuser rooms and server-generated content require independent services |
| RealmDataStore, AppGroupManager | SQLite local state and optional shared snapshot | Restore/export, migration and signing identity tests |

The target is independent behavior parity. None of the rows are certified as identical to Alarmy.
