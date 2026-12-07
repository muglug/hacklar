# Mail and notifications

## Mail

To enable email registration or password recovery, run the SQL migrations and a queue worker. For local development, set `MAIL_MAILER=file` and `MAIL_DIRECTORY` to an existing private directory outside the web root. To deliver through Resend, set `MAIL_MAILER=resend`, `RESEND_API_KEY`, and `MAIL_FROM_ADDRESS`. Set `APP_URL` to the public HTTPS origin so email links reach the correct application.

Mail supports HTML and plain text alternatives, multiple To, Cc, Bcc and Reply-To addresses, and binary attachments with optional inline content IDs. Pass a typed `MailMessage` to `MessageMailer::deliver`. Select `MAIL_MAILER=ses` for AWS SES v2 with `AWS_DEFAULT_REGION`, AWS credentials and `MAIL_FROM_ADDRESS`. Use a comma-separated list such as `resend,ses` for ordered failover. A transport timeout after the provider accepted a message can result in duplicate delivery. Tests can inject `FakeMailer` to inspect notifications without delivering mail.

Use `MailDelivery::send` to send a message with attachments from named disks. Use `enqueue` with a queue and an executor to schedule the same message. A transactional enqueue rolls back with the caller, and workers open stored attachments when they deliver the job. Constructor records for stored attachments take a key and optional disk, name, type, and content ID. For the application mail service, use `Testing\Client::fakeMailer` to capture deliveries.

Configure `APP_KEY` on producers and workers for queued mail and notifications. Their payloads, including email-change confirmation links, are authenticated and encrypted. A queued SMS carries a stable Telnyx idempotency key across attempts. [Telnyx messaging API](https://developers.telnyx.com/api-reference/messages/send-a-message)

`MailMessage` can specify a sender, custom headers, and tags. Queued messages retain those fields. Resend accepts a `resend_template` with a hosted template ID and typed variables. Select the Resend transport for those messages.

## Notifications

The CLI command `notify CHANNEL RECIPIENT SUBJECT TEXT` supports `mail`, `slack`, and `sms`. The Slack channel uses `SLACK_BOT_TOKEN`; its recipient is a channel ID or an incoming webhook URL. SMS uses `TELNYX_KEY` and `SMS_FROM`. Application code can inject an `HttpClient`; tests can use `Testing\FakeHttpClient` to inspect requests.

Use `notify:queue CHANNEL RECIPIENT SUBJECT TEXT` to deliver a mail, Slack or SMS message through the worker. Applications can register their own channel factories on `Notifications` and enqueue messages inside a transaction.

Use `Notifications::sendTo` with a `NotificationPlan<T>` to select routes and render messages for each recipient. Missing routes are skipped. Mail can include HTML and stored attachments. `enqueueTo` stages each recipient and channel as a separate job inside the caller's transaction. Its queue selector can send channels to different lanes, so a retry on one channel leaves other deliveries independent.

## Slack

`Laravel\Slack` follows the Laravel Go `slack` package. A `Slack\Bot` posts a `Slack\Message` to a `Slack\Route`: a channel, sent with `SLACK_BOT_TOKEN` or the route's own token, or an incoming webhook URL. Build message text with `md()` for trusted mrkdwn, `escape()` and `markdownf()` for user text, and `mention()`, `link()` and `date()`. Messages take Block Kit blocks: `Header`, `Section` with `Field`s and an accessory, `Divider`, `Image`, `Context`, `Actions` and `JSONBlock`. They can also reply in a thread, override the bot's name and icon, and hide link previews. A message is checked against Slack's limits before it is sent, and `InvalidMessageException` lists every problem. `RejectedException::permanent()` says whether a retry can help. `builderUrl()` opens the message in Block Kit Builder.

Buttons and menus (`Button`, `Select`, `Overflow`, `UsersSelect` and `ConversationsSelect`) run a typed `Slack\Action`. Its `fields()` travel in the message, so keep them to IDs. Register each action class with the bot and route Slack's Interactivity request URL to `Bot::interactions`. It verifies `SLACK_SIGNING_SECRET` and a five-minute timestamp window, queues the action (with `Bot::useQueue`, or inline without a queue) and answers at once. The action's `Interaction` can `reply` to the user alone, `update` the message or `delete` it. `authorizeUrl` and `install` complete the OAuth flow with `SLACK_CLIENT_ID` and `SLACK_CLIENT_SECRET`. `Slack\Testing\FakeSlack::install($bot)` records posts and answers for assertions. The example posts a review with `slack:post CHANNEL REVIEW`. Its Acknowledge button replies through `/slack/interactions`.

[Back to the documentation index](README.md)
