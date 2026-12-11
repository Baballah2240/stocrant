# Publishing Safeer Driver and Safeer Booking on Google Play

The apps have a Play release path, but are not ready to submit. Complete the release checklist below first.

## Before you build

1. **Host Safeer on HTTPS.** Reviewers need a reachable public HTTPS service; the USB loopback cannot be used. Store builds accept only the configured HTTPS origin and system certificates. Confirm `https://safeer.mohbaba.online` and both app workflows are live before creating bundles or entering review credentials.
2. **Confirm the privacy contact.** Ensure the existing contact in [src/legal.js](../src/legal.js) is monitored and approved for public use.
3. **Back up the upload key.** It was created once by `npm.cmd run mobile:upload-key` at `%USERPROFILE%\.android\safeer-upload.jks` with its passwords in `safeer-upload.properties`. Only your Windows user can read them. Copy both somewhere private. Never commit or share them.
4. **Have the legal text reviewed.** The privacy policy and deletion page are a draft based on what Safeer actually stores.

## Build

    npm.cmd run mobile:release -- --origin https://your.domain

This writes signed `safeer-driver-<code>.aab` and `safeer-booking-<code>.aab` with SHA-256 files to ignored `mobile/releases/play/`. Raise `versionCode` in `android/app/build.gradle` for every upload.

## Play Console

- Create two apps: `sd.safeer.driver` and `sd.safeer.booking`. Enroll in Play App Signing and upload the bundle.
- Privacy policy URL: `https://your.domain/privacy`. Account deletion URL: `https://your.domain/account-deletion`.
- Complete Data safety from an owner-approved inventory of data collected by the apps and hosted service; the existing draft lists booking names/phone numbers, driver/staff account details, station payment records and audit data. Confirm retention, security, processors and deletion behavior against production before attesting. The project has no ad SDK or ad-sharing integration.
- Content rating questionnaire, target audience (not children), and app access: give reviewers a test driver account and a published trip.
- New personal developer accounts created after November 13, 2023 must complete a closed test with at least 12 testers opted in continuously for 14 days before requesting production access. Start on an internal or closed testing track.

## What the store builds do

They target API 36 and need Android 8 or later. They use HTTPS only, with no cleartext traffic and no USB loopback. Navigation is restricted to your one origin. They need no permissions besides internet, have backup off and no advertising, and are signed with the upload key. Debug builds (`npm.cmd run mobile:build`) still use the USB tunnel to this computer.

## Official requirements

- [Google Play target API policy](https://support.google.com/googleplay/android-developer/answer/11926878)
- [New personal account testing requirement](https://support.google.com/googleplay/android-developer/answer/14151465)
- [Prepare your app for review](https://support.google.com/googleplay/android-developer/answer/9859455)