namespace Lara;

use namespace HH\Lib\Vec;
final class InvalidJobPayload extends \RuntimeException {}

final class JobModelMissing extends \RuntimeException {
  public function __construct(public string $model, public mixed $key) {
    parent::__construct('Queued model no longer exists: '.$model);
  }
}

final class JobPayload<T> {
  public function __construct(
    private (function(T): mixed) $encoder,
    private (function(\Lara\Executor, mixed): Awaitable<T>) $decoder,
  ) {}

  public function encodeValue(T $input): mixed {
    return ($this->encoder)($input);
  }

  public function hydrateValue(\Lara\Executor $db, mixed $input): Awaitable<T> {
    return ($this->decoder)($db, $input);
  }

  public function encode(T $input): string {
    $error = null;
    $json = \json_encode_with_error(
      $this->encodeValue($input),
      inout $error,
      \JSON_PRESERVE_ZERO_FRACTION,
    );
    if ($error is nonnull || !($json is string))
      throw new \Lara\InvalidJobPayload('Cannot encode job input as JSON');
    return $json;
  }

  public function hydrate(\Lara\Executor $db, string $payload): Awaitable<T> {
    $error = null;
    $value = \json_decode_with_error(
      $payload,
      inout $error,
      true,
      512,
      \JSON_FB_HACK_ARRAYS,
    );
    if ($error is nonnull)
      throw new \Lara\InvalidJobPayload('Invalid job input JSON');
    return $this->hydrateValue($db, $value);
  }
}

final class JobModel<TRow as nonnull, TKey as nonnull> {
  public function __construct(
    private string $name,
    private (function(TRow): TKey) $key,
    private (function(mixed): TKey) $decodeKey,
    private (function(\Lara\Executor, TKey): Awaitable<?TRow>) $load,
  ) {}

  private function parseKey(mixed $input): TKey {
    try {
      return ($this->decodeKey)($input);
    } catch (\Lara\InvalidJobPayload $error) {
      throw $error;
    } catch (\Throwable $error) {
      throw new \Lara\InvalidJobPayload(
        'Invalid queued key for '.$this->name,
        0,
        $error is \Exception ? $error : null,
      );
    }
  }

  private async function loadRequired(
    \Lara\Executor $db,
    mixed $input,
  ): Awaitable<TRow> {
    $key = $this->parseKey($input);
    $row = await ($this->load)($db, $key);
    if ($row is null) throw new \Lara\JobModelMissing($this->name, $key);
    return $row;
  }

  public function required(): \Lara\JobPayload<TRow> {
    return new \Lara\JobPayload(
      $this->key,
      ($db, $input) ==> $this->loadRequired($db, $input),
    );
  }

  public function optional(): \Lara\JobPayload<?TRow> {
    return new \Lara\JobPayload(
      (?TRow $row) ==> $row is null ? null : ($this->key)($row),
      async ($db, $input) ==> {
        if ($input is null) return null;
        return await $this->loadRequired($db, $input);
      },
    );
  }

  public function many(): \Lara\JobPayload<vec<TRow>> {
    return new \Lara\JobPayload(
      (vec<TRow> $rows) ==> Vec\map($rows, $this->key),
      async ($db, $input) ==> {
        if (!($input is vec<_>))
          throw
            new \Lara\InvalidJobPayload('Expected a list of queued model keys');
        $keys = Vec\map($input, $value ==> $this->parseKey($value));
        $rows = vec[];
        foreach ($keys as $key) {
          $row = await ($this->load)($db, $key);
          if ($row is nonnull) $rows[] = $row;
        }
        return $rows;
      },
    );
  }
}

final class TypedJob<T as nonnull> {
  public function __construct(
    public string $name,
    public \Lara\JobPayload<T> $input,
  ) {}

  public function entry(T $input): \Lara\GroupEntry {
    return
      shape('name' => $this->name, 'payload' => $this->input->encode($input));
  }

  /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can delay typed jobs. */
  public function push(
    \Lara\JobQueue $jobs,
    T $input,
    int $delay = 0,
  ): Awaitable<string> {
    return $jobs->push($this->name, $this->input->encode($input), $delay);
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Applications can use the delivery ID. */
  public function enqueue(
    \Lara\JobQueue $jobs,
    \Lara\Executor $db,
    T $input,
    int $at,
  ): Awaitable<string> {
    return $jobs->enqueue($db, $this->name, $this->input->encode($input), $at);
  }

  public function dispatchSync(
    \Lara\JobQueue $jobs,
    T $input,
    ?\Lara\Transaction $tx = null,
  ): Awaitable<void> {
    return $jobs->dispatchSync($this->name, $this->input->encode($input), $tx);
  }
}
