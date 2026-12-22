# App Store listing (M11)

Everything to paste into App Store Connect. Screenshots: `docs/screenshots/app-store/6.3/` (1206 × 2622, the size
App Store Connect asks for), 6.9" ones in `docs/screenshots/app-store/` (from the
built-in demo).

## App information

| Field | Value |
|---|---|
| Name | Frndstr (if it's taken: "Frndstr – Moments with Friends") |
| Subtitle | Daily moments, self-hosted |
| Category | Social Networking (secondary: Photo & Video) |
| Support URL | https://kurma99.github.io/FRNDSTR/ |
| Privacy Policy URL | https://kurma99.github.io/FRNDSTR/privacy.html |
| Marketing URL | https://github.com/kurma99/FRNDSTR |
| Price | Free |
| Copyright | 2026 your name (as on your developer account) |

## Promotional text (170)

Once a day, at the same moment, you and your friends share what you're up to: front and back camera at
once. On your own server, with no ads and no tracking.

## Description

Frndstr is a daily photo moment for you and your friends, running on a server you control.

Once a day everyone gets the same moment time. Take a photo with the front and back camera at once and
send it to the friends you pick. It's gone after 24 hours. Friends' moments from today stay locked until
you've shared yours.

• Moments: both cameras at once, tap to focus, pinch to resize the small photo, an optional place and caption
• Streaks with each friend, and a shared daily moment time
• Reactions and comments: everyone who sees a moment shares one conversation
• Friends feed: keep a moment public and your friends see it there once its 24 hours are over
• Journal: your moments stay on your iPhone as a calendar you can play back, with a private backup on your server
• Private by design: invite-only, no ads, no analytics, no third-party services

Frndstr needs a Frndstr server. It's free and open source, and runs with one command on a NAS, a
Raspberry Pi or an old laptop: github.com/kurma99/FRNDSTR. No server yet? Tap "Try the demo" to explore
the app with sample friends, right on your iPhone.

## Keywords (100)

moments,bereal,friends,daily photo,dual camera,self-hosted,private,streaks,journal,photo diary

## App Review notes

Frndstr is the app for a self-hosted, invite-only server (open source: github.com/kurma99/FRNDSTR).
Each server is run by a private person for their own group of friends; there's no central service.

To review without a server: on the first screen tap **Try the demo**. It runs the whole app against
sample data inside the app (nothing is sent anywhere): Moments, Friends feed, Journal, comments,
reactions, friend requests, report and block, account deletion. Today's sample moments are locked until
you take your own moment (BeReal-style); the one from last night is open.

- **User-generated content (1.2):** report a moment, comment or person from the ··· menu or a long press;
  block a person (ends the friendship, hides both from each other). Reports go to the server's admins,
  who see them in the server's web dashboard and can delete the comment, remove the moment or delete
  the account. Servers are invite-only.
- **Account deletion (5.1.1(v)):** Settings › Delete account (password required).
- **Plain HTTP (NSAllowsArbitraryLoads):** people connect to their own server by its address on their
  home network or Tailscale (e.g. `http://100.x.y.z:8080`), where there is no certificate. Traffic over
  Tailscale is encrypted by Tailscale itself. HTTPS works too.
- **Local network permission:** for servers on the home network.

## App Privacy

**Data Not Collected.** Apple counts data as collected when the developer or its partners can access it.
Frndstr sends data only to the server the user connects to, run by the user or someone they know; the
developer has no access to any server and the app has no analytics or third-party SDKs.

## Age rating

Answer the questionnaire with:
- Unrestricted web access: No (the dashboard link opens Safari)
- User-generated content: Yes (photos and comments between friends), with reporting and blocking
- Social media: Yes (the Friends feed; reviewers compare it to BeReal)
- Social media disabled for users under 13: No (no age check; the privacy policy says it's not for under-13s)
- Messaging and chat: Yes (comments)
- Everything else: None

Expected result: 13+ or 16+.

## Export compliance

Uses only Apple's standard encryption (HTTPS); exempt. `ITSAppUsesNonExemptEncryption = NO` is already
set, so App Store Connect doesn't ask.
