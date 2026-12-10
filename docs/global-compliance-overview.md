# Global compliance overview

**Status:** Research and review checklist, not a compliance certification or
legal advice. Prepared on December 10, 2026 for Notiflow's documented Android
behavior around version 1.6.8. Publication of 1.6.8 on Google Play has not been
confirmed here.

**Purpose:** Help the maintainer identify privacy, security, consumer and
Google Play issues before releases. This is a worldwide overview, not an
exhaustive list of laws in every country. Availability in a country does not
by itself establish which laws apply. Laws, enforcement and platform rules
change; obtain qualified local advice where needed.

**Scope:** The app is currently free, works primarily on the device, and does
not require an account. No paid features or tax arrangements are assumed.
This document records research and recommendations, not approved app changes.

## What Notiflow handles

- Notification access allows the app to evaluate notification data locally;
  selected activity can include titles, text, app names, timestamps and other
  metadata. Notifications can contain personal or sensitive information about
  the user and other people.
- Activity, Digest, held-notification and Insights database tables use local
  SQLCipher encryption. Rules and settings outside that database are not
  covered by the same encryption. Sensitive-content detection is approximate,
  applies to newly recorded content, and does not guarantee removal of all
  sensitive information or redact older records and imports.
- Activity records have a documented retention period of up to 30 days.
  Settings and rules have different lifetimes; user-created backups are separate
  copies. See [Privacy](privacy.md) for the documented behavior and limitations.
- User-selected backups can include Activity content. Backup files are encoded,
  **not securely encrypted**, and a chosen cloud provider may transfer or store
  them. Google Play update and store sessions are external services with their
  own data practices. See [Selective backup and restore](selective-backup.md)
  and [App updates](app-updates.md).
- No Internet permission or app telemetry is documented. This does not mean
  personal data is never processed: local recording and storage are processing
  in the ordinary privacy-law sense. The exact legal roles and obligations
  depend on the facts and jurisdiction.

## Data inventory and user controls

This inventory summarizes repository documentation, not a completed audit of
every build, dependency or device. Retention describes the documented policy,
not proof that deletion occurred at an exact wall-clock time or that deleted
bytes were physically overwritten. Review the current implementation and
release when a stronger statement is needed.

| Data and purpose | Location and retention | User control and limitations |
| --- | --- | --- |
| Notification titles, text, sub-text, app identity, timestamps, categories and other metadata used for Activity and Digest | Selected events are stored in the encrypted local database; records older than 30 days are documented to be pruned. Older records and imports may contain sensitive text. | Activity's **Clear Log** can target the current filter and selected apps; choose the entire log if the goal is to remove all Activity details. Digest entries can be affected. Clearing Activity does not clear Insights or external backups. |
| Digest windows, held-notification state and read information used to manage and review silenced alerts | Local database; retention and deletion of related metadata should be checked against the current implementation, including empty windows and interrupted operations. | Clear relevant Activity/Digest entries or use **Reset All** for broader local reset. Verify exact effects and failure handling on the shipped build; Android-controlled notifications are separate. |
| Per-app, hourly notification counts and coverage used for Insights | Encrypted local database; Insights documentation describes pruning aggregate buckets older than 30 days. | **Settings -> Backup & Data -> Clear Insights data** clears saved Insights separately from Activity; turning off collection stops new counts but does not itself clear existing counts. Reset All also clears Insights. |
| Managed and history-only app choices, schedules, saved rules, overrides and app settings | Local stores, including preferences outside the encrypted database; no fixed expiry for all such data has been established here. | Edit or remove individual choices and rules, or use **Settings -> Backup & Data -> Reset All**. Reset restores defaults, so new data may be recorded afterwards. |
| Installed-app names, identifiers and icons used to populate app selection and display | Android supplies launcher-app metadata; the shared list and on-demand icons are cached locally in memory. Some selected app metadata is retained with rules. Exact cache lifetimes require implementation verification. | Remove selected apps or reset the relevant rules. An in-memory cache and saved rule data have different lifetimes; do not claim revoking permission erases either automatically. |
| Sensitive-content repeat fingerprints | Bounded, keyed, in-memory cache; entries expire when accessed after 30 seconds, and the cache disappears on process restart. No notification text is stored in this cache. | Reset All and restore clear this cache. Detection is heuristic and does not guarantee all sensitive content or metadata is hidden. |
| Technical database key material and migration artifacts | A wrapped database secret and Android Keystore key support encryption. Migration can temporarily retain plaintext or encrypted files, particularly after failure. The key is retained after Reset All. | Reset All removes database user rows but does not remove the technical key. Failure must not be reported as a successful reset; physical erasure from storage is not guaranteed. |
| Optional exported backup | File saved to a user-selected destination, potentially including a cloud provider. Rules and saved rules are included; settings, Insights and Activity are optional. Files are encoded, not securely encrypted. | The user manages each saved copy at its destination. Reset All and deleting app data do not delete exported files; importing a backup can reintroduce selected older content. |
| Support messages and attachments | Information voluntarily submitted through a support channel may be retained by that provider under its rules. Actual channels and retention have not been audited here. | Avoid submitting notification text, backups, credentials or other sensitive material in public issues. Assess the provider's controls and any developer-held copies separately. |

**Permission is not deletion.** Revoking notification access stops future
listener access while revoked, but does not by itself delete prior records,
settings or user-created backups. Activity may begin recording again after
access is restored, depending on settings.

## Priority actions for the maintainer

The following are **review findings and recommendations**, not findings that
the app violates a law. Play Console settings and the installed release were
not inspected for this document.

1. **Publish and verify the revised privacy policy.** `PRIVACY_POLICY.md`,
   `docs/privacy-policy.html` and the GitHub Pages source `docs/index.html`
   have been revised in the workspace to describe local recording, optional
   exports and providers, retention, encryption scope and detection limits.
   The live page still has the older wording until the changes are published.
   After publication, verify the live page and its links, and review the policy
   against current behavior and applicable requirements before relying on it.
2. **Check the in-app policy and permission disclosure.** Google Play requires
   a privacy policy link in the listing and within the app. A search of `lib/`
   did not find an explicit link to the policy; verify the installed app and
   Play Console before concluding one is missing. Onboarding explains that
   notification access filters notifications, but its permission text should
   also be reviewed against Play's prominent-disclosure rules for background
   access and recording. Confirm whether additional disclosure and affirmative
   consent are required for each relevant flow; Android permission alone is not
   automatically a substitute. See the [User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en).
3. **Review the Play Data safety form.** Compare every answer with all active
   releases, libraries, system integrations and user-initiated exports.
   Google's form defines collection and sharing for its own purposes, with
   specific on-device and user-initiated-transfer rules; do not assume those
   definitions settle legal obligations or automatically determine every form
   answer. Keep evidence of the review and update declarations when behavior
   changes.
4. **Protect and explain backups.** Confirm the export warning is visible and
   accurate, optional Activity starts unchecked, and users understand that
   exported copies can contain sensitive text and are not encrypted. Consider
   stronger backup protection as a separate product decision; do not describe
   existing backups as password-protected or encrypted.
5. **Make privacy requests safe.** Provide a suitable contact route and
   instructions for deleting the local data the app controls. Do not ask users
   to post notification content or backup files in a public GitHub issue.
   Explain that a separately exported file must also be handled at its chosen
   destination; don't promise remote deletion of data the developer cannot
   access. Get advice on any applicable rights and response procedures.
6. **Check audience and policy declarations.** Confirm the Play target-audience,
   ads, content-rating and other App content declarations match the actual
   app. Consider children's privacy requirements if children are a target
   audience or other relevant facts trigger them; a free app is not exempt.
7. **Avoid misleading safety claims.** Do not promise all sensitive data is
   hidden, every notification is delivered later, all app data is encrypted,
   or the app can reliably protect calls or emergency alerts. Clarify that
   detection, notification handling and recovery have limitations.

## Legal applicability and decision record

For each market selected for legal review, record the following without placing
real notification text or personal data in this repository:

1. **Facts:** developer establishment, distribution and target markets, app
   version, intended audience, available features, data involved and any
   developer-operated support or website services.
2. **Scope and roles:** relevant law and effective date; why it may apply;
   who determines purposes and means; and whether a provider has a separate or
   shared role. Do not decide this solely from the absence of a server.
3. **Purpose and legal basis:** assess each processing purpose separately.
   Consider potentially sensitive or special-category information and data
   about people other than the device owner. Record any applicable additional
   conditions, not just a generic label such as "consent".
4. **Notice and rights:** assess required policy contents, timing and language,
   access or deletion rights, available exceptions and how a person can exercise
   their rights. A device permission and a privacy-law legal basis are different
   questions.
5. **Accountability:** assess whether a representative, data protection
   officer, processing record or impact assessment is required; document why or
   why not. A DPIA is not automatically required merely because the app handles
   notifications, but may be required if applicable criteria are met.
6. **Transfers and vendors:** identify actual recipients and countries, then
   assess whether a regulated transfer occurs and whether safeguards or other
   requirements apply. Do not assume a user selecting a cloud provider makes
   every legal question disappear.
7. **Outcome:** record source and version, reviewer, date, outstanding
   questions, next review date and any decision to obtain local legal advice.
   Use **not assessed** until there is evidence; don't mark a market compliant
   simply because an official source is linked.

Start with the [European Commission's obligations guidance](https://commission.europa.eu/law/law-topic/data-protection/information-business-and-organisations/obligations_en)
for EU notice, privacy-by-design, breach and impact-assessment concepts. These
are conditional examples, not conclusions about Notiflow.

## Handling privacy requests

**Proposed operational procedure; contact route and legal applicability remain
to be confirmed.**

1. Provide a usable contact route and tell users not to post notification
   contents or `.notiflow` files publicly. Record receipt date, request type,
   jurisdiction if known, assigned responder and applicable deadline in a
   private, access-controlled register containing only necessary details.
2. Identify what the developer actually holds or controls, such as a support
   message, versus data only on the user's device or in their chosen backup
   provider. Confirm identity only when reasonably necessary and appropriate;
   do not request a backup as a routine identity check.
3. Determine with legal guidance whether the request applies to the developer
   and what access, correction, erasure, restriction, portability or other
   action is required. Do not promise to retrieve or remotely delete local
   database contents that the developer cannot access.
4. Give accurate device instructions appropriate to the request: the correct
   Activity filter and app selection, the separate **Clear Insights data**
   control, or **Reset All**. Explain that Reset All preserves permissions,
   technical keys and certain onboarding markers, restores defaults and does
   not delete external backups. It can remove rules and other data, so let the
   user choose and confirm destructive actions themselves.
5. Consider support-provider copies and user-selected external backups
   separately. Explain known limits and refer the user to the provider where
   appropriate; don't imply Notiflow can control that provider.
6. Respond, document the outcome and securely retain the minimum case record
   needed under an established retention policy. Record reasons and escalation
   for refusals or delays when applicable. Do not copy private content into
   public issues or this document.

For example, where the EU GDPR applies, the European Commission says requests
should generally be answered without undue delay and in principle within one
month; exceptions and other jurisdiction-specific rules must be assessed.
See [requests from individuals](https://commission.europa.eu/law/law-topic/data-protection/information-business-and-organisations/dealing-requests-individuals_en).

## Incident response

**Proposed procedure; no incident or reporting obligation is asserted.**

1. Record when the issue was detected and, if applicable, when the responsible
   organization became aware. Assign an incident lead and preserve evidence
   securely without collecting unnecessary notification content.
2. Assess confidentiality, integrity and availability: what data and builds
   could be affected, which users or providers may be involved, whether
   exploitation is confirmed, and what remains unknown. Examples include an
   exposed support attachment, a compromised signing or release system, an
   unexpectedly readable backup or data loss during migration.
3. Contain the issue safely, coordinate with affected providers, and evaluate
   whether a release or distribution needs to be paused. Preserve evidence;
   do not tell users to uninstall the app or delete data as a blanket response.
4. Determine whether it is a personal-data breach and assess applicable legal,
   contractual and Google Play notification requirements. Seek qualified advice
   promptly. Where the EU GDPR applies, its controller notification rule can
   require notice to the authority within 72 hours after becoming aware unless
   the breach is unlikely to risk individuals' rights; high-risk cases can also
   require notice to individuals. Timing and duties elsewhere can differ.
5. Document risk assessment, decisions, notifications, remediation and
   follow-up even if notification is not required where applicable. Explain
   only verified facts and material uncertainty; update affected users when
   facts change.

See the [European Data Protection Board's breach guidance](https://www.edpb.europa.eu/sme/assess-the-risks/data-breaches_en).

## External services and potential transfers

| Service or destination | What to investigate | Current limitation |
| --- | --- | --- |
| Google Play | Store and update interactions; Play Console declarations; relevant Google documentation, independent service roles and any developer-visible reports. | Notiflow's app privacy claims do not describe all processing by Google Play. No actual Play account configuration or provider agreement was reviewed. |
| GitHub and support channels | Public issue contents, attachments, account details, access controls, retention and any private channel used for requests. | Public issues are not a safe place for backups or notification contents. No provider retention or cross-border processing analysis has been completed. |
| User-selected file or cloud provider | Destination, provider terms, access, retention, sharing, cross-device synchronization and transfer geography of a user-created backup. | Notiflow does not control every destination. A provider may access an unencrypted backup; actual recipients and legal roles depend on the user's choice and circumstances. |
| Dependencies and future integrations | Whether any SDK, native component, embedded service or future change handles or transmits data; provider disclosures and agreements where applicable. | The documented no-Internet design is not a substitute for checking each release and its integrations. |

For an actual transfer, record sender, recipient, categories, countries,
purpose, applicable rules, safeguards and evidence. A cross-border rule must
be assessed on its facts; local processing alone is not proof of an
international transfer. See the [ICO's international-transfer guidance](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/international-transfers/).

## Geographic frameworks to investigate

This table is a starting point, not country-by-country coverage. A jurisdiction
may apply because of the developer's establishment, the users targeted, the
activities involved or other criteria. Local processing does not automatically
exclude the app from privacy rules. Have counsel assess the actual facts,
including developer role, user access, children, sensitive data and any
third-party services.

| Region | Framework and questions to assess | Official starting point |
| --- | --- | --- |
| European Economic Area | GDPR: territorial scope, controller/processor roles, lawful basis, transparency, rights, security and potential special-category data. A local-only design does not by itself decide applicability or the lawful basis. | [European Commission GDPR guidance](https://commission.europa.eu/law/law-topic/data-protection/information-business-and-organisations_en) |
| United Kingdom | UK GDPR and the Data Protection Act framework: assess territorial scope, notices, rights and security separately from the EU. | [ICO UK GDPR guidance](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/) |
| United States | Federal and state rules differ. California's CCPA applies only where its statutory criteria are met; do not assume it applies to every app. Assess children's privacy, consumer-protection and other state rules as relevant. | [California Civil Code definitions](https://leginfo.legislature.ca.gov/faces/codes_displaySection.xhtml?sectionNum=1798.140.&lawCode=CIV); [Google Play Families policy](https://support.google.com/googleplay/android-developer/answer/9893335?hl=en) |
| Canada | PIPEDA and potentially provincial laws: assess applicability, purposes, consent, safeguards, retention and rights for the actual activity. | [Office of the Privacy Commissioner of Canada](https://www.priv.gc.ca/en/privacy-topics/privacy-laws-in-canada/the-personal-information-protection-and-electronic-documents-act-pipeda/) |
| Australia | Privacy Act and Australian Privacy Principles: coverage depends on the organization and applicable exceptions; assess consumer and other laws separately. | [Australian Information Commissioner](https://www.oaic.gov.au/privacy/privacy-legislation/the-privacy-act) |
| Brazil | Investigate LGPD applicability and local requirements with qualified advice; the regulator's current guidance should be checked. | [Brazilian data protection authority](https://www.gov.br/anpd/pt-br) |
| India | Investigate the Digital Personal Data Protection framework, commencement dates, rules and applicable obligations; do not assume all provisions are in force on the same date. | Ministry of Electronics and Information Technology: `https://www.meity.gov.in/` (not accessible during this research; verify before relying on it) |
| Japan | Investigate the Act on the Protection of Personal Information, scope, notices, rights and any relevant international-transfer requirements. The regulator notes that English translations are reference material and Japanese texts have legal effect. | [Personal Information Protection Commission](https://www.ppc.go.jp/en/legal/) |
| South Korea | Investigate personal-information protection law, scope, notices and any applicable transfer requirements with local advice. | [Personal Information Protection Commission](https://pipc.go.kr/eng/) (regulator starting page; detailed law and current requirements not verified here) |
| China | Investigate the Personal Information Protection Law, territorial scope, sensitive information, notices and cross-border rules with local advice. Distribution and practical availability are not established by this entry. | [Cyberspace Administration publication of the law](https://www.cac.gov.cn/2021-08/20/c_1631050028355286.htm) (Chinese; check current law and related rules) |
| Other countries | Not individually researched. Identify actual distribution markets and prioritize local legal and store requirements, including privacy, children's rules, consumer rights, accessibility, sanctions and local restrictions as applicable. | Local regulator and official legislation for each market; research pending. |

## Free app and future changes

Because Notiflow is currently free, sales tax on a purchase price is not an
immediate app-sale question. That does **not** establish that the developer has
no tax, registration, reporting or other obligations. Donations, ads,
subscriptions, payments, different distribution arrangements or business
activities can change the analysis. Consult a tax professional for the
developer's actual circumstances, especially before monetization.

Review this overview before adding analytics, ads, accounts, remote storage,
new SDKs, sensitive permissions, children as a target audience, or paid
features. Such changes can affect legal obligations, user disclosures, Play
declarations and security practices.

## Release and maintenance checklist

- [ ] Confirm countries of distribution, developer circumstances and target
      audience; record which jurisdictions counsel has assessed.
- [ ] Verify the actual Play listing and in-app policy links, their public
      availability and consistency with the shipped build.
- [ ] Review notification-access explanation, consent where required, backup
      warnings, retention, user controls and privacy contact.
- [ ] Recheck Play Data safety and App content declarations against the actual
      build, active releases, dependencies and applicable policies.
- [ ] Review data minimization, encryption boundaries, deletion, exported
      copies, key-loss recovery and incident-response responsibilities.
- [ ] Review country-specific legal requirements with qualified counsel where
      appropriate; record unresolved questions instead of marking them done.
- [ ] Revisit official sources before significant releases, market expansion or
      material data-handling changes, and periodically even without a release.
      Record the date, scope, source and outcome of each review.

### Review register

These are **unassigned and not verified**, not completed obligations. The
maintainer should appoint an owner and link non-sensitive evidence for each
review. Store private legal advice and request records in an appropriate
restricted location, not this public repository.

| Review item | Owner | Status | Evidence / last reviewed | Next review |
| --- | --- | --- | --- | --- |
| Release data inventory and deletion controls | Unassigned | Not assessed | Pending | Before relying on the inventory for a release |
| Live privacy policy and in-app link | Unassigned | Not assessed | Pending | Before relying on current disclosures |
| Notification access and export disclosures | Unassigned | Not assessed | Pending | Before relying on current disclosures |
| Play Data safety and App content declarations | Unassigned | Not assessed | Pending | Before submitting the affected release |
| Distribution markets and applicable legal frameworks | Unassigned | Not assessed | Pending | Before asserting market compliance |
| Support channel, privacy requests and incident response | Unassigned | Not assessed | Pending | Before relying on these procedures |
| Providers, SDKs and potential transfers | Unassigned | Not assessed | Pending | Before adding or changing integrations |

## Sources and limitations

Official sources reviewed on December 10, 2026 include the
[European Commission](https://commission.europa.eu/law/law-topic/data-protection/information-business-and-organisations/application-gdpr_en),
[Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en),
[Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en),
[App content guidance](https://support.google.com/googleplay/android-developer/answer/9859455?hl=en),
and the authorities linked in the table. The Brazil link is a regulator
starting page, not a completed LGPD analysis; the South Korean regulator link
is also a starting point. Japan's English legal material may not reflect the
latest amendments, and China-specific requirements beyond the linked law have
not been reviewed. Some official sources, including India's ministry and the
US FTC, could not be retrieved during this research; their rules have not been
independently verified here. No legal professional has reviewed this document,
and no jurisdiction has been certified compliant.
