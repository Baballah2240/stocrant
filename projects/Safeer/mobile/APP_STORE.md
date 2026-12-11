# Safeer App Store preparation

Two separate iOS apps are configured in `mobile/ios/Safeer.xcodeproj`:

| App | Bundle ID | Initial route |
| --- | --- | --- |
| Safeer Driver | `sd.safeer.driver` | `/driver` |
| Safeer Booking | `sd.safeer.booking` | `/marketplace` |

The SwiftUI shell provides a native connection indicator, retry, back navigation and share controls. Its WKWebView requires HTTPS and allows in-app navigation only on `safeer.mohbaba.online`; other links open outside the app. The shared website still provides authentication and transport features. No credentials or signing certificates are included. `PrivacyInfo.xcprivacy` declares no tracking, collected data or required-reason API use by this native shell; Apple privacy disclosures must describe the complete hosted web service and must be checked against actual collection before submission.

## Build on a Mac

This repository does not include an iOS build machine. Open `Safeer.xcodeproj` in Xcode on macOS, select the `Safeer Driver` or `Safeer Booking` scheme, choose a simulator to develop, then select a generic iOS device and Archive for distribution. The shared schemes are committed with the project. Use marketing version 0.16.5 and build 16500 for the initial archive; increment the build number for every upload. Current App Store Connect uploads require a build made with Xcode 26 or later. Set the Apple team and signing in Xcode using the owner's developer account; do not put certificates, provisioning profiles, API keys or passwords in this repository. App Store Connect needs a matching app record for each bundle ID before upload.

## Before submitting either app

- Confirm the production site and every route reviewers need are available over public HTTPS, with privacy and deletion pages linked in-app.
- Review the privacy text, support contact, retention/deletion behavior and each App Privacy disclosure against the real service and applicable law. The current legal pages are drafts.
- The current deletion page tells staff and drivers to contact their manager or email support. It does not provide a complete in-app account-deletion initiation flow. Because these apps support account creation, complete and review that flow before submission.
- Apple guideline 4.2 expects meaningful app utility beyond a repackaged website. These targets currently provide a native shell around the existing website, so App Review acceptance is uncertain. Add and validate useful native product functionality, or obtain an App Review decision, before treating the apps as submission-ready.
- Prepare localized English and Arabic names, descriptions, keywords, support/privacy URLs, age rating, review notes and screenshots for required device sizes. Give reviewers a working account and transport data only through App Store Connect review notes, never source files.
- Enroll in the Apple Developer Program and verify the account holder/team. Membership is currently USD $99 per year (regional pricing may differ). No account has been created or charged for this work.
- Test login, booking/driver workflows, Arabic RTL, external links, low connectivity and account deletion on supported iPhones/iPads before archive upload.

This is source/configuration preparation only. There is no signed archive or IPA, TestFlight build, App Store Connect app record, submission or publication in this project yet.

## Store policy references

- [App Review Guidelines, including 4.2 and privacy](https://developer.apple.com/app-store/review/guidelines/)
- [Account deletion requirement](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/)
- [Upload builds and current Xcode version requirement](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
- [Apple Developer Program enrollment and fee](https://developer.apple.com/help/account/membership/program-enrollment/)
