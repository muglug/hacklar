namespace Lara;

use namespace HH\Lib\Str;

type OpenQueuedDelivery = shape('payload' => string, 'legacy' => bool);

final class QueuedDelivery {
  const string PREFIX = 'lara-queue:v1:';

  public function __construct(
    private string $purpose,
    private ?(function(): Encrypter) $resolve,
  ) {}

  public function seal(string $payload): string {
    return self::PREFIX.$this->encrypter()->encrypt($this->domain().$payload);
  }

  public function open(string $payload): OpenQueuedDelivery {
    if (!Str\starts_with($payload, self::PREFIX)) {
      // Queued versions before encryption wrote a JSON object directly.
      if (Str\starts_with(Str\trim_left($payload), '{'))
        return shape('payload' => $payload, 'legacy' => true);
      throw new InvalidJobPayload('Unknown queued delivery format');
    }
    $encrypter = $this->encrypter();
    try {
      $plaintext =
        $encrypter->decrypt(Str\strip_prefix($payload, self::PREFIX));
    } catch (\UnexpectedValueException $_) {
      throw new InvalidJobPayload('Invalid encrypted queued delivery');
    }
    $domain = $this->domain();
    if (!Str\starts_with($plaintext, $domain))
      throw new InvalidJobPayload('Queued delivery belongs to another job');
    return shape(
      'payload' => Str\strip_prefix($plaintext, $domain),
      'legacy' => false,
    );
  }

  private function domain(): string {
    return "larahack.queued-delivery\0".$this->purpose."\0";
  }

  private function encrypter(): Encrypter {
    $resolve = $this->resolve ?? Encrypter::configured<>;
    return $resolve();
  }
}
