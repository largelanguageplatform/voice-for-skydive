# Llynx Voice for Skydive

### Hear what Skydive is doing on your Mac.

You talk to [Skydive](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) on your Mac as usual, and Llynx speaks what Skydive is doing. Talk over Llynx to make it stop.

It is not made by or affiliated with OpenAI.

## What you need

- A Mac with Apple silicon and macOS 26 or later, which Skydive needs. Llynx itself also builds and runs on macOS 15.
- Skydive.
- A [Llynx](https://api.llynx.io) API key with credit.

## Set up

Download the disk image from this repo's Releases page, or [build the app](#build). It opens a Setup window with these steps:

1. **Tell Skydive to share its progress.** In the ChatGPT app, open Skydive's settings, then Custom instructions, then Edit. Paste this at the end and save:

   > While you work, keep updating the task’s title. Before each main step, set it to one short sentence, in my language, saying what you are doing or what you found. When you finish, set it to your full answer.

2. **Add your Llynx key and pick a voice.**
3. **Allow the microphone**, so that you can stop Llynx by talking. Everything else works without it.
4. **Start.** Press Control–Option–L in any app, or use the widget. The same keys stop it.

Llynx speaks Arabic, Bengali, Chinese, English, French, German, Gujarati, Hindi, Japanese, Marathi, Portuguese, Punjabi, Romanian, Russian, Slovak, Spanish and Tamil. It works out the language of each title, and uses English when it isn't sure.

## Privacy

Llynx reads only your Skydive task titles, never your conversation history. It sends new titles to the Llynx speech API to be spoken. Under the API terms, Llynx may store that text, have people review it and use it to train its models. Don't use this app for confidential work. The microphone is only used to notice when you talk over Llynx, and its sound is never saved or sent. Your key stays in your Mac's Keychain.

See the [Privacy Notice](https://api.llynx.io/privacy) and [Terms](https://api.llynx.io/terms?version=2.0).

## Build

With Xcode installed (tested with 26.3):

```bash
bash package.sh
open "build/Llynx for Skydive.app"
```

This runs the tests first. To run only those, use `bash tests/Reader/run.sh`. They are silent and need no key, because they use a stand-in for the speech API.

Without a signing identity, macOS treats each rebuild as a new app. It won't let the new one read your saved key, and may ask for the microphone again. Either clear the old key and enter it again:

```bash
security delete-generic-password -s io.llynx.skydive-preview
```

or sign every build with the same Apple identity, using its name from `security find-identity -v -p codesigning`:

```bash
SIGN_ID="Apple Development: …" bash package.sh
```

## How it works

`SkydiveTitles` reads the titles from Skydive's task list on your Mac, read-only. `Voice` streams each new one from the speech API and plays it. `Microphone` notices when you talk. `Reader` ties them together, and `App`, `Widget` and `Setup` are what you see.

- Skydive's task list isn't a published interface, so a Skydive update can break this.
- The speech API takes up to 2,000 characters at a time. Llynx can't speak a longer title.
- If Llynx stops too easily or not easily enough, quit it, change how loud a voice must be, and open it again. The default is -45; -40 needs a louder voice:

  ```bash
  defaults write io.llynx.skydive-preview voiceLevel -40
  ```

## Licence

[MIT](LICENSE). It covers the code in this repo, not the Llynx name, logo, voices or speech API.
