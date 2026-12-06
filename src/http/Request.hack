namespace Lara;

use namespace HH\Lib\{IO, Str};

final class Request {
  public Deferred $deferred;
  public WorkContext $context;
  public ?string $principal = null;
  public ?string $csrfToken = null;
  public ?Session $session = null;
  public ?Logger $logger = null;
  public ?Span $span = null;
  public ?string $route = null;
  public dict<string, string> $parameters = dict[];
  private ?nonnull $authenticatedUser = null;
  private int $sessionAuthVersion = 0;
  public function __construct(
    public string $method,
    public string $path,
    public string $body = '',
    public dict<string, string> $headers = dict[],
    public dict<string, string> $cookies = dict[],
    public dict<string, string> $query = dict[],
    public string $remoteAddress = '',
    public dict<arraykey, mixed> $form = dict[],
    public string $rawQuery = '',
    public string $scheme = 'http',
    private dict<arraykey, mixed> $uploads = dict[],
    private ?IO\ReadHandle $rawBody = null,
  ) {
    $this->deferred = new Deferred();
    $this->context = new WorkContext();
  }

  public function setSessionUser(
    BrowserSessionIdentity $identity,
    nonnull $user,
  ): void {
    $this->setRequestUser($identity['principal'], $user);
    $this->csrfToken = $identity['csrf'];
  }

  public function setRequestUser(string $principal, ?nonnull $user): void {
    $this->principal = $principal;
    $this->authenticatedUser = $user;
    $this->csrfToken = null;
  }

  public function user<<<__Enforceable>> reify TUser as nonnull>(): ?TUser {
    $user = $this->authenticatedUser;
    return $user is TUser ? $user : null;
  }

  public function sessionAuthVersion(): int {
    return $this->sessionAuthVersion;
  }

  public function clearSessionUser(): void {
    $this->sessionAuthVersion++;
    $this->authenticatedUser = null;
    $this->principal = null;
    $this->csrfToken = null;
  }

  public static function capture(
    ?(function(string, string): bool) $streamBody = null,
  ): Request {
    $server = \HH\global_get('_SERVER') as dict<_, _>;
    $method = ($server['REQUEST_METHOD'] ?? null) as string;
    $uri = ($server['REQUEST_URI'] ?? null) as string;
    $parts = Str\split($uri, '?', 2);
    $stream = $streamBody is nonnull && $streamBody($method, $parts[0]);
    $body = '';
    if (!$stream) $body = \file_get_contents('php://input') as string;
    $headers = dict[];
    foreach (\HH\get_headers_secure() as $key => $values) {
      $name = Str\lowercase($key);
      $headers[$name] = Str\join($values, $name === 'cookie' ? '; ' : ', ');
    }
    $cookies = dict[];
    foreach (\HH\parse_cookies($headers['cookie'] ?? '') as $key => $value) {
      if ($key is string && $value is string) $cookies[$key] = $value;
    }
    $query = dict[];
    $raw = \HH\global_get('_GET') as dict<_, _>;
    foreach ($raw as $key => $value) {
      if ($key is string && $value is string) $query[$key] = $value;
    }
    return new Request(
      $method,
      $parts[0],
      $body,
      $headers,
      $cookies,
      $query,
      ($server['REMOTE_ADDR'] ?? '') as string,
      \HH\global_get('_POST') as dict<_, _>,
      $parts[1] ?? '',
      ($server['HTTPS'] ?? '') === 'on' || ($server['HTTPS'] ?? '') === '1'
        ? 'https'
        : 'http',
      \HH\global_get('_FILES') as dict<_, _>,
      $stream ? IO\request_input() : null,
    );
  }

  public function bodyStream(): IO\ReadHandle {
    return $this->rawBody ?? new IO\MemoryHandle($this->body);
  }
  public function prefers(vec<string> $offered): ?string {
    $accept = Str\lowercase($this->headers['accept'] ?? '');
    if (Str\trim($accept) === '') return $offered[0] ?? null;
    $best = null;
    $bestQuality = 0.0;
    $bestPosition = \PHP_INT_MAX;
    foreach ($offered as $type) {
      $candidate = Str\lowercase($type);
      $major = Str\split($candidate, '/', 2)[0];
      $specificity = -1;
      $quality = 0.0;
      $position = 0;
      foreach (Str\split($accept, ',') as $i => $range) {
        $parts = Str\split($range, ';');
        $media = Str\trim($parts[0]);
        $match = $media === $candidate
          ? 2
          : ($media === $major.'/*' ? 1 : ($media === '*/*' ? 0 : -1));
        if ($match < 0 || $match < $specificity) continue;
        $q = 1.0;
        foreach (\HH\Lib\Vec\drop($parts, 1) as $parameter) {
          $p = Str\split(Str\trim($parameter), '=', 2);
          if (Str\trim($p[0]) === 'q') {
            $weight = Str\trim($p[1] ?? '');
            $q = \HH\Lib\Regex\matches(
              $weight,
              re'/^(?:0(?:\.[0-9]{0,3})?|1(?:\.0{0,3})?)$/D',
            )
              ? (float)$weight
              : 0.0;
          }
        }
        if ($match === $specificity && $q <= $quality) continue;
        $specificity = $match;
        $quality = $q;
        $position = $i;
      }
      if (
        $quality > 0.0 &&
        (
          $quality > $bestQuality ||
          ($quality === $bestQuality && $position < $bestPosition)
        )
      ) {
        $best = $type;
        $bestQuality = $quality;
        $bestPosition = $position;
      }
    }
    return $best;
  }

  public function files(string $field): dict<string, UploadedFile> {
    return UploadedFile::collect($this->uploads, $field);
  }
  public function file(string $path): ?UploadedFile {
    $base = Str\split($path, '.', 2)[0];
    return $this->files($base)[$path] ?? null;
  }
  public function isForm(): bool {
    $type = Str\lowercase(
      Str\trim(Str\split($this->headers['content-type'] ?? '', ';', 2)[0]),
    );
    return $type === 'application/x-www-form-urlencoded' ||
      $type === 'multipart/form-data';
  }
  public function input(): dict<arraykey, mixed> {
    return $this->isForm() ? $this->form : $this->jsonObject();
  }

  public function jsonObject(): dict<arraykey, mixed> {
    $data = \json_decode($this->body, true, 512, \JSON_FB_HACK_ARRAYS);
    if (!($data is dict<_, _>))
      throw new HttpError(400, 'Expected a JSON object');
    return $data;
  }
}
