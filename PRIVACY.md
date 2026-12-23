# Plaza privacy

Plaza is a personal macOS app used by one person (its author) on his own Macs.

- Plaza reads the signed-in user's own YouTube subscriptions, playlists and Watch Later via the YouTube Data API
  (`youtube.readonly`), only to show them in the app.
- Everything stays on the Mac: no server, no analytics, no data is sent anywhere except to the services
  themselves (YouTube, Vimeo, Substack, Patreon, PBS, and each podcast's own host).
- If connected, Plaza reads the shows you follow from the Podcasts app's library on that Mac. It never changes it.
- Settings shows each service's logo, fetched once from DuckDuckGo's icon service. Only the service's domain is sent.
- Tokens are kept in the macOS Keychain on that Mac. Nothing is shared with third parties.
- To revoke access: https://myaccount.google.com/permissions

Contact: adamwilcox99@gmail.com
