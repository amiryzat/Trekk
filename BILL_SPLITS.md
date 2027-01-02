# Bill Splits delivery checklist

Since build 255 and Android 0.34.0 Bill Splits open from Paybacks. What friends still owe comes from `PaybackLedger`, so money paid back without naming a bill counts there too. See Paybacks in CLAUDE.md.

Goal — scan or enter a bill, split every sen, save once, settle and share it on either phone while preserving old bills and balances.

- [x] Read project guidance and Fable, inventory existing Bill Split, ledger, storage and sync. Baseline clean main at build 119. Connected iPhone and Android, tests restricted to simulators.
- [x] Research and verify model options, package and runtime availability, pricing, privacy and resource costs.
- [x] Acquire, crop, rotate, enhance and recognise images on device. Reconstruct rows, handle overlap and uncertain prices, review and correct.
- [x] Interpret English and Malay receipts, validate totals, support offline and optional assignment proposals.
- [x] Test four methods, charges, quantities, multiple payers, overpayments, reconciliation and exact KFC example on both platforms.
- [x] Sync new records in items with per-account local drafts, protect links, match bank rows, preserve history and reversible settlements.
- [x] Verify personal expenses, cash movements, budgets, reports, obligations and net worth for both payer scenarios.
- [x] Connect More → People, transaction details, debts, history, editor, participant reuse, favourites, items, settlement and sharing previews.
- [x] Run targeted iOS and Android tests, inspect screens, benchmark and distinguish synthetic from camera checks.
- [x] Review changes independently against Fable, address findings, update docs, version and check release builds.
- [x] Pushed to main and verified build 120 installed on Amvx. Android lint passed with 94 warnings, including three KTX suggestions in new code. Xcode reported existing concurrency warnings on account screens.
- [x] Verified the Xiaomi 15T updated in place to 0.12.0 (version code 50) on 26 December 2026. Android compilation succeeded.

## Evidence and limits

No bill-split screenshots or physical receipt photos were attached here. References/Belanje contains the feature notes and BNPL images. Use the supplied workflow and arithmetic example, with synthetic fixtures clearly identified.

## Scanner decisions

- iOS 27 uses [Vision](https://developer.apple.com/documentation/vision) with accurate recognition and supported English and Malay locales. [VisionKit](https://developer.apple.com/documentation/visionkit) handles camera document capture. Neither adds model files to Trekk. [RecognizeDocumentsRequest](https://developer.apple.com/documentation/vision/recognizedocumentsrequest) can extract tables, but thermal receipts often lack headers, and the existing bounds-based row builder also supports those slips. [ML Kit on iOS](https://developers.google.com/ml-kit/vision/text-recognition/v2/ios) would add about 38 MB per script SDK.
- Arm64 Android 10+ uses the already bundled [ML Kit Latin text recognizer](https://developers.google.com/ml-kit/vision/text-recognition/v2/android) 16.0.1. Google estimates about 4 MB per script and architecture. No additional weights ship with this release. [Document Scanner](https://developers.google.com/ml-kit/vision/doc-scanner/android) would require an initial Play services download. Capture uses the camera and photo picker with in-app rotate and crop. Both platforms try the original first, then a contrast and grayscale pass if needed. Add overlapping pages in order. Exact boundary overlap is removed and repeated lines flagged. Different OCR readings of the same line can evade this check.
- Rules interpret receipts. Language assistance only proposes item ownership after a user supplies a description. Android can send unresolved descriptions, item names and participant names to [Gemini Nano](https://developers.google.com/ml-kit/genai/prompt/android) locally. The [device list](https://developers.google.com/ml-kit/genai) includes Xiaomi 15T. The shared AICore model size varies and was not measured. Trekk checks availability, skips busy or unavailable inference and applies quota backoff. No automatic model acquisition by this scanner. Review the [GenAI terms](https://developers.google.com/ml-kit/genai-terms), especially age and audience restrictions, before public distribution.
- No new dependencies, inference fees or receipt-processing server. [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR) would require a second runtime and weights. A [Qwen3 0.6B](https://huggingface.co/Qwen/Qwen3-0.6B) model under Apache 2.0 at four bits would need roughly 300 MB for weights alone, before caches and [llama.cpp](https://github.com/ggml-org/llama.cpp), [MLX Swift](https://github.com/ml-explore/mlx-swift) or a [Core ML](https://developer.apple.com/documentation/coreml) conversion. A vision-language model would also process pixels. No measured local accuracy gain justified either download. No Apple Foundation Models use for receipt interpretation. These are engineering estimates, not comparative model trials.
- Original images are transient. Use the photo library to keep a personal copy. No in-app attachment store. The existing cloud sync includes accepted fields and optional references. Share previews omit account numbers and private receipt metadata. [PayNet](https://paynet.my/personal-solutions/duitnow-qr.html) supports sharing a personal QR from a banking app. Keep this separate. Trekk does not process QR payments or treat a shared message as proof.

## Current editor

The SharedBill editor starts manual and transaction-linked splits at Equally. Starting from a receipt opens By item. Inactive receipt lines and adjustments stay on the bill and only By item validates them. Scanning inside By item appends reviewed rows. Confirm a receipt-total change for an unlinked bill, or fix the item breakdown against the linked expense. Use Multiple people when a linked expense represents only your contribution.

The form starts with the centred BNPL amount entry. Secondary amounts hug their value and align to the trailing edge. The split method uses the Statistics selector track, hosted as a form header on iOS. Item and adjustment headings place the amount and disclosure indicator alongside the name. Stars and minus-circle buttons are inline, and the selected payer must be changed before removal. The centred discard prompt can save a local draft and close the editor, or discard the draft. The summary separates personal spending from the outstanding payments involving you. Item allocation, adjustment eligibility, included prices and distribution remain editable under More options. Quantity is stored as a whole number, with one as the minimum for a purchased item. Choose adjustment types for their default direction. A saved adjustment keeps its arithmetic until deliberately edited. Historical refund-based splits keep their existing editor and accounting model.

## Ledger and recovery

SharedBill holds stable IDs, item weights, charges and original contributions. BillPayment syncs independently so two offline repayments survive. Replaying the same record is idempotent. Two separately typed payments have different IDs even with identical amounts. Check for overpayment and undo an accidental second entry. The server resolves concurrent edits to the same bill by its existing newest-edit rule. Missing or inconsistent links block changes pending reconciliation. No database migration, new login or signing changes.

Personal spending uses personalSen. Group cash out minus cash in minus personal spending gives the receivable, or the negative of the payable. This holds across partial repayment and a change to an already paid bill. Undo removes a generated settlement transaction or restores an existing linked transaction. Deletion first requires undoing repayments. Keep both phones updated before editing shared bills. Older versions cannot interpret the new extra fields.

## Checks

- Both calculation suites reproduce the supplied four-line arithmetic with synthetic labels. Discount shares in sen are 205, 115 and 100. Final shares are 1843, 1034 and 899, with 2877 owed to the payer. Equal gives 1259, 1259 and 1258. Both suites cover uneven, percentage, multiple payers, scoped adjustments, invalid allocations and varied invariant checks.
- iOS simulator passed 38 targeted tests and one UI test covering Home, scanner entry, manual editor, keyboard, participant addition and discard. Android passed eight JVM tests and seven emulator tests including the shared JSON fixture, ledger, simulated sync, OCR and a UI journey through linked purchase, sharing preview, repayment and activity restart. Light iOS and dark Android were visually checked.
- Synthetic image with two items and a labelled total, processed by the real engines. Both extracted 350 and 500 sen and reconciled to 850. The iOS synthetic test also feeds the recognized lines through assignment, save, sharing text, settlement and reload. Vision measured 1.04, 2.09 and 3.12 seconds, ML Kit 475 and 232 ms on separate simulator or emulator runs under differing host load. No cross-platform speed claim. Example release outputs about 35 MiB for the uncompressed iOS app and 44 MiB for Android APK.
- [ ] Real photos, gallery picker, live camera, faded and long receipts, physical device Nano quality, WhatsApp handoff, battery, peak memory, cold start, accessibility audit and real correction rates remain unverified. Capture a consented set of 30–50 varied receipts before reporting field accuracy. No real receipts were available here. No external messages sent.
