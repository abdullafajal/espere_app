# Play Console answers

For `in.espere.app` **with ads** (1.11.0 and later). If a release has no ads, answer "No" to Ads and leave
out the rows marked AdMob. You are responsible for the answers: check them against the console's wording.

Sources, read on 22 Dec 2026:
- [AdMob data disclosure](https://developers.google.com/admob/android/privacy/play-data-disclosure) (the page describes SDK 25.6.0; the app uses 25.5.0)
- [Ad serving modes](https://developers.google.com/admob/android/privacy/ad-serving-modes)
- [Advertising ID](https://support.google.com/googleplay/android-developer/answer/6048248)

## Ads

**Yes, my app contains ads.**

## Advertising ID

**Does your app use advertising ID? No.** The final manifest has no
`com.google.android.gms.permission.AD_ID`: Espere removes it, because it shows only non-personalised ads.
CI checks this on every test build.

## Data safety

- Does the app collect or share any of the required user data types? **Yes**
- Is all of it encrypted in transit? **Yes** (HTTPS; AdMob uses TLS)
- Can users ask for their data to be deleted? **Yes**: https://espere.in/delete-account.html

| Data type | Collected | Shared | Required or optional | Why |
| --- | --- | --- | --- | --- |
| Name | Yes | No | Required | App functionality, Account management |
| Email address | Yes | No | Required | App functionality, Account management |
| User IDs (username, account id) | Yes | No | Required | App functionality, Account management |
| Purchase history (expenses you log) | Yes | No | Required | App functionality |
| Other financial info (income, budgets, savings, who owes whom) | Yes | No | Required | App functionality |
| Photos (profile photo) | Yes | No | Optional | App functionality |
| Other user-generated content (notes) | Yes | No | Optional | App functionality |
| Precise location ("Save where I spend", off by default) | Yes | No | Optional | App functionality |
| Approximate location | Yes | **Yes (AdMob: from the IP address)** | Required | App functionality; Advertising or marketing, Analytics, Fraud prevention |
| App interactions | **Yes (AdMob)** | **Yes (AdMob)** | Required | Advertising or marketing, Analytics, Fraud prevention |
| Crash logs | **Yes (AdMob)** | **Yes (AdMob)** | Required | Advertising or marketing, Analytics, Fraud prevention |
| Diagnostics | **Yes (AdMob)** | **Yes (AdMob)** | Required | Advertising or marketing, Analytics, Fraud prevention |
| Device or other IDs | Yes (push token; **AdMob: app set ID**) | **Yes (AdMob)** | Required | App functionality (push); Advertising or marketing, Analytics, Fraud prevention |

Notes
- "Shared" means given to a third party. Hosting (PythonAnywhere) and push (Firebase) work for Espere as
  service providers. What people in a Split group see is shared by the user's own action. Neither counts as shared.
- **Not collected:** notification text (Auto-track) and scanned bills are read only on the phone.
- Never sent to AdMob: financial entries, payees, notification text, receipts, saved places, name, email, user ID.

## Content rating

- Answer the questionnaire again after adding ads, and say yes if it asks about ads.
- Ads must suit the app's rating. Espere asks AdMob only for ads rated G (general audiences).
- Users can interact or share information with each other: yes (Split groups, friends).
- Shares the user's physical location with other users: no (friends never see places).

## Target audience

- **18 and over** only. Ads change nothing here. Do not add child age groups: the app would then
  have to follow the Families policy, which has its own ad rules.
- Appeals to children: No.

## Other links

- Privacy policy: https://espere.in/privacy.html (must be live with its Advertising section when the release with ads goes out)
- Financial features: personal finance tracking only; no loans, payments or investments.
