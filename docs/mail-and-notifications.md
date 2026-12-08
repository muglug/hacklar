# Mail and notifications

## Mail

Mail is Laravel's `Illuminate\Mail`. To enable email registration or password recovery, run the SQL migrations and a queue worker. Set `APP_URL` to the public HTTPS origin so email links reach the correct application.

The example app builds a `MailManager` from the environment (`mailManager()` in `example/accounts.hack`) and binds it as `Illuminate\Contracts\Mail\Factory`. `MAIL_MAILER` names one mailer or a comma-separated failover list such as `resend,ses`:

- `file`: development only; writes each message as JSON to `MAIL_DIRECTORY`, an existing private directory outside the web root.
- `resend`: needs `RESEND_API_KEY` and `MAIL_FROM_ADDRESS`.
- `ses`: AWS SES v2 with `AWS_DEFAULT_REGION`, AWS credentials and `MAIL_FROM_ADDRESS` (`SES_ENDPOINT` overrides the endpoint).
- `log` and `array`: Laravel's log and in-memory transports.

`MAIL_FROM_ADDRESS` and `MAIL_FROM_NAME` set the global sender (Laravel's defaults: `hello@example.com` and `APP_NAME`). A transport timeout after the provider accepted a message can result in duplicate delivery.

Mail is a `Mailable` subclass. Override `envelope()`, `content()`, `attachments()` and `headers()`, or `build()`, as in Laravel. There is no Blade: a view is a `MailView`, an async callback that renders the body from the view data, for example with `XhpEngine::renderNode` over XHP, or a named view rendered through the view factory (`view()->make($name, $data)->render()`). `Content` takes `view`/`html`/`text` callbacks or `htmlString`. Markdown mail is not supported. Send with `$mail->mailer()->send($mailable)`, `$mail->mailer()->to($address)->send($mailable)`, or `raw()`/`plain()`/`html()` with a message callback. Attachments come from paths, data, `Attachment::fromStorageDisk` (read when the mail is sent) or `Attachable` objects; `embed()` and `embedData()` inline images. Tags and metadata become `X-Tag` and `X-Metadata-*` headers, which the SES and Resend transports map to provider tags.

Queued mail is a `SendQueuedMailable` job named `mail.send`. Mailables implementing `ShouldQueue`, or sent with `queue()`/`later()`, go through the bus dispatcher; `(new SendQueuedMailable($mailable))->enqueue($jobs, $tx)` stages the job inside the caller's transaction. Register the worker handler with `SendQueuedMailable::register($jobs, $factory)`. Hack cannot rebuild an object from its class name, so the job carries the rendered mail and the worker sends an equivalent base `Mailable`.

Configure `APP_KEY` on producers and workers for queued mail and notifications. Their payloads, including email-change confirmation links, are authenticated and encrypted. A queued SMS carries a stable Telnyx idempotency key across attempts. [Telnyx messaging API](https://developers.telnyx.com/api-reference/messages/send-a-message)

In tests, bind a `MailFake` as the mail factory (`fakeMailer()` in `tests/support/FeatureTest.hack` does this). Its assertions take the mailable class and an optional callback, count or addresses: `$fake->assertSent(WelcomeMail::class, $mail ==> $mail->hasTo('a@example.test'))`, `assertQueued`, `assertNothingOutgoing` and the rest of Laravel's API. A `MailManager` mailer config takes a `client` key, so transports can be tested with `Testing\FakeHttpClient`.

## Notifications

Notifications are Laravel's `Illuminate\Notifications`. A notification extends `Notification` and overrides `via()` and the `toMail()`, `toDatabase()`, `toBroadcast()` or `toArray()` methods it needs; Laravel's other optional methods (`shouldSend`, `afterSending`, `databaseType`, `viaConnections`, `viaQueues`, `withDelay` and the rest) are overridable defaults. Notifiable classes use `Notifiable` (or `RoutesNotifications`) and override `routeNotificationForMail()` or `routeNotificationFor()`; `AnonymousNotifiable::route()` sends on demand. Send with `$user->notify($notification)` or the `ChannelManager` (bound as `Contracts\Notifications\Dispatcher`), passing a transaction to queue only on commit.

The built-in channels are `mail`, `database` and `broadcast`. Custom channels implement `HackCompat\Notifications\NotificationChannel` and are registered with `extend('name', $container ==> ...)`, since Hack cannot construct a channel from a class name. The example registers `sms` (Telnyx, `TELNYX_KEY` and `SMS_FROM`) and `slack` (`SLACK_BOT_TOKEN`; the route is a channel ID or an incoming webhook URL) in `notifications()` in `example/accounts.hack`. The database channel writes Laravel's `notifications` table; a model whose schema JSON sets `"database_notification": true` extends `DatabaseNotification`, with `markAsRead()`, `markAsUnread()` and the read and unread scopes.

`MailMessage` has no Markdown renderer. Without a view, it renders Laravel's `notifications::email` layout (greeting, lines, action button, salutation and subcopy) as XHP HTML and as plain text lines; `markdown($name)` renders a named view from the view factory instead, and `view()`/`text()` take `MailView` callbacks. `toMail()` may also return a `Mailable`.

Notifications implementing `ShouldQueue` are queued as one `SendQueuedNotifications` job (`notification.send`) per notifiable and channel, so a retry on one channel leaves the others alone. Hack cannot rebuild objects from class names, so each queued notification class, and each notifiable class other than `AnonymousNotifiable`, registers an encoder and decoder in the manager's `queuedNotifications()` registry, on producers and workers. Register the worker handler with `SendQueuedNotifications::register($jobs, $manager)`. A queued SMS sends the notification ID as its Telnyx idempotency key, which stays the same across retries.

The CLI commands `notify CHANNEL RECIPIENT SUBJECT TEXT` and `notify:queue CHANNEL RECIPIENT SUBJECT TEXT` send an `App\TextNotification` (or its queued form) on `mail`, `slack` or `sms` to an on-demand notifiable. Tests can use `Testing\FakeHttpClient` to inspect the channels' requests.

## Slack

`Laravel\Slack` follows the Laravel Go `slack` package. A `Slack\Bot` posts a `Slack\Message` to a `Slack\Route`: a channel, sent with `SLACK_BOT_TOKEN` or the route's own token, or an incoming webhook URL. Build message text with `md()` for trusted mrkdwn, `escape()` and `markdownf()` for user text, and `mention()`, `link()` and `date()`. Messages take Block Kit blocks: `Header`, `Section` with `Field`s and an accessory, `Divider`, `Image`, `Context`, `Actions` and `JSONBlock`. They can also reply in a thread, override the bot's name and icon, and hide link previews. A message is checked against Slack's limits before it is sent, and `InvalidMessageException` lists every problem. `RejectedException::permanent()` says whether a retry can help. `builderUrl()` opens the message in Block Kit Builder.

Buttons and menus (`Button`, `Select`, `Overflow`, `UsersSelect` and `ConversationsSelect`) run a typed `Slack\Action`. Its `fields()` travel in the message, so keep them to IDs. Register each action class with the bot and route Slack's Interactivity request URL to `Bot::interactions`. It verifies `SLACK_SIGNING_SECRET` and a five-minute timestamp window, queues the action (with `Bot::useQueue`, or inline without a queue) and answers at once. The action's `Interaction` can `reply` to the user alone, `update` the message or `delete` it. `authorizeUrl` and `install` complete the OAuth flow with `SLACK_CLIENT_ID` and `SLACK_CLIENT_SECRET`. `Slack\Testing\FakeSlack::install($bot)` records posts and answers for assertions. The example posts a review with `slack:post CHANNEL REVIEW`. Its Acknowledge button replies through `/slack/interactions`.

[Back to the documentation index](README.md)
