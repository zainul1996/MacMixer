# Security

Report vulnerabilities using [private vulnerability reporting](https://github.com/zainul1996/MacMixer/security/advisories/new). Include a minimal reproduction, the affected revision, OS and browser versions. Remove real page titles, audio, paths, tokens and personal data.

The main branch is the only maintained development line. There are no supported binary releases yet.

MacMixer processes playback in memory. Its optional Chrome extension communicates through a per-user native host and Unix socket. Browser permissions, tab identity, peer validation, unintended audio capture, restoration and local data exposure are security-sensitive. A local process with control of your account can change your app or unpacked extension files.

Software mute can end if the process exits or the output changes. Use hardware controls when silence is essential.
