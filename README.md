# Burmese RAG for iPhone

Ask questions about your Burmese documents, offline with a downloaded model (Gemma 4 E2B, 3.1 GB, Apache 2.0) or using your own API key (OpenAI, Gemini, OpenRouter, Claude or any OpenAI-compatible server).
Zawgyi detection, syllable splitting and keyword search run on the phone. Only the question and the matching passages are sent to the chosen service.

## Build

`xcodegen generate` on a Mac, or push to GitHub and let **iOS CI** build it.
Text engine tests: `swift test --package-path Packages/BurmeseRAGCore` (expected values come from the Python `burmese-rag`).

## Release to TestFlight

Run **Actions > Release**. Needs an app with bundle ID `com.aungthuhein.burmeserag` in App Store Connect and the repository secrets
`APPLE_TEAM_ID`, `APPSTORE_KEY_ID`, `APPSTORE_ISSUER_ID`, `APPSTORE_PRIVATE_KEY`.

## Not yet included

- Meaning-based (embedding) search
- DOCX files and scanned PDFs

The Zawgyi detector is ported from Google's myanmar-tools (Apache 2.0, see `THIRD_PARTY_LICENSE_myanmar-tools.txt`).
