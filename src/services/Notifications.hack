namespace Lara;

use namespace HH\Lib\{C, Regex, Vec};

interface NotificationChannel {
  public function send(
    string $to,
    string $subject,
    string $text,
  ): Awaitable<void>;
}

final class SlackChannel implements NotificationChannel {
  public function __construct(
    private HttpClient $http,
    private string $token,
  ) {}
  private static function decode(string $body): mixed {
    return \json_decode($body, true);
  }
  public async function send(
    string $to,
    string $subject,
    string $text,
  ): Awaitable<void> {
    await $this->post($to, $subject."\n".$text);
  }
  public async function post(
    string $to,
    string $text,
    vec<dict<string, mixed>> $blocks = vec[],
    ?string $thread = null,
  ): Awaitable<void> {
    $payload = dict['channel' => $to, 'text' => $text];
    if (!\HH\Lib\C\is_empty($blocks)) $payload['blocks'] = $blocks;
    if ($thread is nonnull) $payload['thread_ts'] = $thread;
    $response = await $this->http->request(
      'POST',
      'https://slack.com/api/chat.postMessage',
      dict[
        'Authorization' => 'Bearer '.$this->token,
        'Content-Type' => 'application/json',
      ],
      \json_encode($payload) as string,
    );
    $data = self::decode($response['body']);
    invariant(
      $response['status'] === 200 &&
        $data is dict<_, _> &&
        ($data['ok'] ?? false) === true,
      'Slack rejected notification',
    );
  }
}

final class SmsChannel implements NotificationChannel {
  public function __construct(
    private HttpClient $http,
    private string $token,
    private string $sender,
  ) {}
  public function send(
    string $to,
    string $subject,
    string $text,
  ): Awaitable<void> {
    return $this->deliver($to, $subject, $text, null);
  }

  public function sendQueued(
    string $to,
    string $subject,
    string $text,
    string $idempotencyKey,
  ): Awaitable<void> {
    invariant(
      Regex\matches($idempotencyKey, re'/^[a-zA-Z0-9_-]{1,128}$/D'),
      'Invalid SMS idempotency key',
    );
    return $this->deliver($to, $subject, $text, $idempotencyKey);
  }

  private async function deliver(
    string $to,
    string $subject,
    string $text,
    ?string $idempotencyKey,
  ): Awaitable<void> {
    $headers = dict[
      'Authorization' => 'Bearer '.$this->token,
      'Content-Type' => 'application/json',
    ];
    if ($idempotencyKey is nonnull)
      $headers['Idempotency-Key'] = $idempotencyKey;
    $response = await $this->http->request(
      'POST',
      'https://api.telnyx.com/v2/messages',
      $headers,
      \json_encode(dict[
        'from' => $this->sender,
        'to' => $to,
        'text' => $subject."\n".$text,
      ]) as string,
    );
    invariant(
      $response['status'] >= 200 && $response['status'] < 300,
      'SMS service returned HTTP %d',
      $response['status'],
    );
  }
}

type NotificationMessage = shape(
  'channel' => string,
  'to' => string,
  'subject' => string,
  'text' => string,
);

type NotificationContent = shape('subject' => string, 'text' => string);
type NotificationMail =
  shape('message' => MailMessage, ?'stored' => vec<StoredMailAttachment>);
type NotificationMessages = shape(
  ?'mail' => NotificationMail,
  ?'channels' => dict<string, NotificationContent>,
);
type NotificationPlan<T> = shape(
  'recipients' => vec<T>,
  'routes' => (function(T): dict<string, string>),
  'messages' => (function(T): Awaitable<NotificationMessages>),
);

type PreparedNotification = shape(
  'mail' => ?NotificationMail,
  'channels' => vec<NotificationMessage>,
);

final class Notifications {
  const string JOB = 'notification.send';
  private dict<string, (function(): NotificationChannel)> $channels = dict[];
  private QueuedDelivery $queued;

  public function __construct(
    private ?(function(): MailDelivery) $mail = null,
    ?(function(): Encrypter) $queueEncryption = null,
  ) {
    $this->queued = new QueuedDelivery(self::JOB, $queueEncryption);
  }

  public function channel(
    string $name,
    (function(): NotificationChannel) $resolve,
  ): void {
    invariant(
      $name !== '' && !\HH\Lib\C\contains_key($this->channels, $name),
      'Duplicate or empty notification channel',
    );
    $this->channels[$name] = $resolve;
  }

  public async function send(NotificationMessage $message): Awaitable<void> {
    await $this->deliver($message, null);
  }

  private function deliver(
    NotificationMessage $message,
    ?string $idempotencyKey,
  ): Awaitable<void> {
    $resolve = $this->channels[$message['channel']] ?? null;
    invariant($resolve is nonnull, 'Unknown notification channel');
    $channel = $resolve();
    if ($channel is SmsChannel && $idempotencyKey is nonnull)
      return $channel->sendQueued(
        $message['to'],
        $message['subject'],
        $message['text'],
        $idempotencyKey,
      );
    return
      $channel->send($message['to'], $message['subject'], $message['text']);
  }

  public async function sendTo<T>(NotificationPlan<T> $plan): Awaitable<void> {
    $outgoing = await $this->prepare($plan);
    foreach ($outgoing as $recipient) {
      $mail = $recipient['mail'];
      if ($mail is nonnull)
        await $this->mailDelivery()
          ->send($mail['message'], $mail['stored'] ?? vec[]);
      foreach ($recipient['channels'] as $message)
        await $this->send($message);
    }
  }

  public async function enqueueTo<T>(
    Transaction $tx,
    NotificationPlan<T> $plan,
    (function(string): JobQueue) $selectQueue,
    int $at,
  ): Awaitable<vec<string>> {
    $outgoing = await $this->prepare($plan);
    if (C\is_empty($outgoing)) return vec[];
    return await $tx->savepoint(async $scope ==> {
      $ids = vec[];
      $queues = dict[];
      foreach ($outgoing as $recipient) {
        $mail = $recipient['mail'];
        if ($mail is nonnull) {
          $queues['mail'] ??= $selectQueue('mail');
          $ids[] = await $this->mailDelivery()->enqueue(
            $queues['mail'],
            $scope,
            $mail['message'],
            $at,
            $mail['stored'] ?? vec[],
          );
        }
        foreach ($recipient['channels'] as $message) {
          $channel = $message['channel'];
          $queues[$channel] ??= $selectQueue($channel);
          $ids[] =
            await $this->enqueue($queues[$channel], $scope, $message, $at);
        }
      }
      return $ids;
    });
  }

  private function mailDelivery(): MailDelivery {
    $resolve = $this->mail;
    invariant($resolve is nonnull, 'Configure rich notification mail delivery');
    return $resolve();
  }

  private async function prepare<T>(
    NotificationPlan<T> $plan,
  ): Awaitable<vec<PreparedNotification>> {
    $outgoing = vec[];
    $routes = $plan['routes'];
    $messages = $plan['messages'];
    foreach ($plan['recipients'] as $recipient) {
      $destination = $routes($recipient);
      $contents = await $messages($recipient);
      $address = $destination['mail'] ?? '';
      $mail = $address === '' ? null : ($contents['mail'] ?? null);
      if ($mail is nonnull) {
        invariant(
          $this->mail is nonnull,
          'Configure rich notification mail delivery',
        );
        $message = $mail['message'];
        $message['to'] = Vec\unique(Vec\concat(vec[$address], $message['to']));
        MessageMailer::validateMetadata($message);
        $mail['message'] = $message;
      }
      $channels = vec[];
      foreach ($contents['channels'] ?? dict[] as $name => $body) {
        $route = $destination[$name] ?? '';
        if ($route === '') continue;
        invariant(
          $name !== 'mail',
          'Use the rich mail field for notification email',
        );
        invariant(
          C\contains_key($this->channels, $name),
          'Unknown notification channel',
        );
        $channels[] = shape(
          'channel' => $name,
          'to' => $route,
          'subject' => $body['subject'],
          'text' => $body['text'],
        );
      }
      if ($mail is nonnull || !C\is_empty($channels))
        $outgoing[] = shape('mail' => $mail, 'channels' => $channels);
    }
    return $outgoing;
  }

  public function register(JobQueue $jobs): void {
    $jobs->manage(
      self::JOB,
      async ($attempt, $payload) ==> {
        $opened = $this->queued->open($payload);
        list($message, $key) = self::decode($opened, $attempt->id);
        await $this->deliver($message, $key);
      },
      $_ ==> shape(),
    );
  }

  private static function decode(
    OpenQueuedDelivery $opened,
    string $jobId,
  ): (NotificationMessage, string) {
    try {
      $data = self::decodeObject($opened['payload']);
      if ($opened['legacy']) {
        $key = \hash('sha256', self::JOB."\0".$jobId) as string;
        return tuple($data as NotificationMessage, $key);
      }
      $message = ($data['message'] ?? null) as NotificationMessage;
      $key = ($data['delivery'] ?? null) as string;
      invariant(
        Regex\matches(
          $key,
          re'/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/D',
        ),
        'Invalid notification delivery identity',
      );
      return tuple($message, $key);
    } catch (\Throwable $_) {
      throw new InvalidJobPayload('Invalid queued notification');
    }
  }

  private static function decodeObject(string $payload): dict<arraykey, mixed> {
    return \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS)
      as dict<_, _>;
  }

  public async function enqueue(
    JobQueue $jobs,
    Executor $tx,
    NotificationMessage $message,
    int $at,
  ): Awaitable<string> {
    invariant(
      \HH\Lib\C\contains_key($this->channels, $message['channel']),
      'Unknown notification channel',
    );
    $payload = \json_encode(shape(
      'message' => $message,
      'delivery' => Identifiers::uuid4(),
    ));
    invariant($payload is string, 'Cannot encode queued notification');
    return
      await $jobs->enqueue($tx, self::JOB, $this->queued->seal($payload), $at);
  }
}
