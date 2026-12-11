namespace Illuminate\Filesystem;

use namespace HH\Lib\{File, IO, OS, Regex, Str, Vec};
final class AwsS3V3Adapter
    extends FilesystemAdapter
    implements
        \Hacklar\ConditionalDisk,
        \Illuminate\Contracts\Filesystem\Cloud {

    const int PART_SIZE = 8 * 1024 * 1024;
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $endpoint,
        private string $bucket,
        private ?\Hacklar\AwsSigning $signing = null,
        private bool $pathStyle = true,
        private string $publicBase = '',
        private bool $private = false,
        dict<string, mixed> $config = dict[],
    ) {
        $config['visibility'] ??= $private ? 'private' : 'public';
        parent::__construct($config);
        invariant(
            Regex\matches(
                $endpoint,
                re'#^https?://[a-zA-Z0-9.-]+(?::[0-9]+)?$#D',
            ),
            'Expected S3 endpoint origin',
        );
        invariant(
            Regex\matches($bucket, re'/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/D'),
            'Invalid S3 bucket',
        );
        invariant(
            $publicBase === '' ||
                Regex\matches(
                    $publicBase,
                    re'#^https?://[A-Za-z0-9.-]+(?::[0-9]+)?(?:/[A-Za-z0-9_.~/-]*)?$#D',
                ),
            'Invalid S3 public URL',
        );
    }

    private function base(): string {
        return $this->endpoint.($this->pathStyle ? '/'.$this->bucket : '');
    }

    public function publicUrl(string $key): string {
        invariant(!$this->private, 'Private disk requires a temporary URL');
        $url = $this->url($key);
        return $this->publicBase === ''
            ? $url
            : Str\trim_right($this->publicBase, '/').
            Str\strip_prefix($url, $this->base());
    }

    public function url(string $path): string {
        invariant(
            $path !== '' && Str\length($path) <= 1024,
            'Invalid S3 key length',
        );
        $segments = Str\split($path, '/');
        foreach ($segments as $segment)
            invariant(
                $segment !== '' && $segment !== '.' && $segment !== '..',
                'Invalid object path',
            );
        return $this->base().
            '/'.
            Str\join(Vec\map($segments, $s ==> \rawurlencode($s)), '/');
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function providesTemporaryUrls(): bool {
        return true;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public function providesTemporaryUploadUrls(): bool {
        return true;
    }

    // A presigned GET URL valid until the expiration (at most seven days).
    <<__Override>>
    public async function temporaryUrl(
        string $path,
        \DateTimeInterface $expiration,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $options = dict[],
    ): Awaitable<string> {
        return await $this->presignedUrl(
            $path,
            'GET',
            (int)$expiration->getTimestamp() - \time(),
        );
    }

    // A presigned PUT URL valid until the expiration; the upload needs no
    // extra headers.
    <<__Override>>
    public async function temporaryUploadUrl(
        string $path,
        \DateTimeInterface $expiration,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $options = dict[],
    ): Awaitable<\HackCompat\Filesystem\TemporaryUploadUrl> {
        return shape(
            'url' => await $this->presignedUrl(
                $path,
                'PUT',
                (int)$expiration->getTimestamp() - \time(),
            ),
            'headers' => dict[],
        );
    }

    private async function presignedUrl(
        string $key,
        string $method,
        int $seconds,
    ): Awaitable<string> {
        invariant(
            ($method === 'GET' || $method === 'PUT') &&
                $seconds > 0 &&
                $seconds <= 604800,
            'Invalid signed object request',
        );
        $sign = $this->signing;
        invariant(
            $sign is nonnull &&
                $sign['origin'] === $this->endpoint &&
                $sign['service'] === 's3',
            'Configure S3 signing credentials',
        );
        $credentials = await \Hacklar\AwsCredentialChain::forSigning($sign);
        $now = \time();
        $expires = $credentials['expires'] ?? null;
        if ($expires is nonnull) {
            $seconds = \HH\Lib\Math\minva($seconds, $expires - $now);
            invariant($seconds > 0, 'AWS signing credentials have expired');
        }
        $stamp = \gmdate('Ymd\THis\Z', $now) as string;
        $day = Str\slice($stamp, 0, 8);
        $scope = $day.'/'.$sign['region'].'/s3/aws4_request';
        $params = dict[
            'X-Amz-Algorithm' => 'AWS4-HMAC-SHA256',
            'X-Amz-Credential' => $credentials['access_key'].'/'.$scope,
            'X-Amz-Date' => $stamp,
            'X-Amz-Expires' => (string)$seconds,
            'X-Amz-SignedHeaders' => 'host',
        ];
        if ($credentials['token'] !== '')
            $params['X-Amz-Security-Token'] = $credentials['token'];
        $pairs = vec[];
        foreach (Vec\sort(Vec\keys($params)) as $name)
            $pairs[] = $name.'='.\rawurlencode($params[$name]);
        $query = Str\join($pairs, '&');
        $url = $this->url($key);
        $path = Str\strip_prefix($url, $this->endpoint);
        $host = Str\lowercase(Str\split($this->endpoint, '://', 2)[1]);
        $canonical = $method.
            "\n".
            $path.
            "\n".
            $query.
            "\nhost:".
            $host.
            "\n\nhost\nUNSIGNED-PAYLOAD";
        $text = "AWS4-HMAC-SHA256\n".
            $stamp.
            "\n".
            $scope.
            "\n".
            (\hash('sha256', $canonical) as string);
        $derived = 'AWS4'.$credentials['secret'];
        foreach (vec[$day, $sign['region'], 's3', 'aws4_request'] as $part)
            $derived = \hash_hmac('sha256', $part, $derived, true) as string;
        return $url.
            '?'.
            $query.
            '&X-Amz-Signature='.
            (\hash_hmac('sha256', $text, $derived) as string);
    }
    private static function check(\Hacklar\ClientResponse $response): void {
        if ($response['status'] < 200 || $response['status'] >= 300)
            throw new \RuntimeException(
                'S3 returned HTTP '.(string)$response['status'],
            );
    }

    public async function stat(string $key): Awaitable<?\Hacklar\FileMetadata> {
        $response = await $this->http
            ->request('HEAD', $this->url($key), dict[], null);
        if ($response['status'] === 404) return null;
        self::check($response);
        $headers = $response['headers'] ?? dict[];
        $modified = \strtotime($headers['last-modified'][0] ?? '');
        return shape(
            'size' =>
                \Hacklar\Value::integer($headers['content-length'][0] ?? null),
            'modified' => $modified as int,
            'type' => $headers['content-type'][0] ?? 'application/octet-stream',
        );
    }

    private function directoryPrefix(string $directory): string {
        if ($directory === '') return '';
        $this->url($directory);
        return $directory.'/';
    }

    private async function listObjects(
        string $prefix,
        bool $recursive,
    ): Awaitable<(vec<string>, vec<string>)> {
        $base = $this->base().
            '/?list-type=2&encoding-type=url&prefix='.
            \rawurlencode($prefix);
        if (!$recursive) $base .= '&delimiter=%2F';
        $token = '';
        $files = vec[];
        $directories = vec[];
        do {
            $url = $base.
                (
                    $token === ''
                        ? ''
                        : '&continuation-token='.\rawurlencode($token)
                );
            $response = await $this->http->request('GET', $url, dict[], null);
            self::check($response);
            $xml = new \DOMDocument();
            invariant(
                $xml->loadXML($response['body'], \LIBXML_NONET),
                'Invalid S3 listing',
            );
            foreach ($xml->getElementsByTagName('Key') as $node) {
                $files[] = \urldecode($node->textContent);
            }
            foreach ($xml->getElementsByTagName('CommonPrefixes') as $group)
                $directories[] =
                    Str\strip_suffix(\urldecode($group->textContent), '/');
            $next = '';
            foreach (
                $xml->getElementsByTagName('NextContinuationToken') as $node
            )
                $next = $node->textContent;
            invariant(
                $next === '' || $next !== $token,
                'S3 listing repeated its token',
            );
            $token = $next;
        } while ($token !== '');
        return tuple($files, $directories);
    }

    public async function files(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>> {
        list($objects, $_) = await $this->listObjects(
            $this->directoryPrefix($directory ?? ''),
            $recursive,
        );
        return
            Vec\sort(Vec\filter($objects, $key ==> !Str\ends_with($key, '/')));
    }
    public async function directories(
        ?string $directory = null,
        bool $recursive = false,
    ): Awaitable<vec<string>> {
        list($_, $directories) = await $this->listObjects(
            $this->directoryPrefix($directory ?? ''),
            false,
        );
        if ($recursive)
            for ($i = 0; $i < \HH\Lib\C\count($directories); $i++) {
                list($_, $children) = await $this->listObjects(
                    $this->directoryPrefix($directories[$i]),
                    false,
                );
                foreach ($children as $child)
                    $directories[] = $child;
            }
        return Vec\sort($directories);
    }

    public async function makeDirectory(string $path): Awaitable<bool> {
        $url = $this->url($path).'/';
        self::check(await $this->http->request('PUT', $url, dict[], ''));
        return true;
    }

    public async function directoryExists(string $path): Awaitable<bool> {
        invariant($path !== '', 'Expected storage directory');
        $marker = await $this->http
            ->request('HEAD', $this->url($path).'/', dict[], null);
        if ($marker['status'] !== 404) {
            self::check($marker);
            return true;
        }
        list($objects, $directories) =
            await $this->listObjects($this->directoryPrefix($path), false);
        return $objects !== vec[] || $directories !== vec[];
    }

    public async function deleteDirectory(string $directory): Awaitable<bool> {
        invariant($directory !== '', 'Expected storage directory');
        $directories = await $this->directories($directory, true);
        list($objects, $_) =
            await $this->listObjects($this->directoryPrefix($directory), true);
        foreach ($objects as $object)
            if (!Str\ends_with($object, '/')) await $this->delete($object);
        foreach (
            Vec\reverse(Vec\concat(vec[$directory], $directories)) as $child
        )
            self::check(await $this->http
                ->request('DELETE', $this->url($child).'/', dict[], null));
        return true;
    }

    public async function readStream(
        string $path,
    ): Awaitable<?IO\CloseableReadHandle> {
        $client = $this->http;
        if (!($client is \Hacklar\CurlClient)) {
            $body = await $this->read($path);
            return $body is null ? null : new IO\MemoryHandle($body);
        }
        using $temporary = File\temporary_file('lara-s3-download-');
        $local = $temporary->getHandle();
        $reply = await $client->stream(
            'GET',
            $this->url($path),
            dict[],
            null,
            ($status, $chunk) ==> {
                if ($status !== 200) return;
                while ($chunk !== '') {
                    $bytes = OS\write($local->getFileDescriptor(), $chunk);
                    invariant($bytes > 0, 'Cannot stage S3 response');
                    $chunk = Str\slice($chunk, $bytes);
                }
            },
        );
        if ($reply['status'] === 404) return null;
        self::check($reply);
        // A second handle survives unlinking the spool file on scope exit.
        return File\open_read_only($local->getPath());
    }

    public async function writeStream(
        string $path,
        IO\ReadHandle $resource,
        ?int $limit = null,
    ): Awaitable<bool> {
        $url = $this->url($path);
        invariant($limit is null || $limit >= 0, 'Invalid storage size limit');
        $first = await $resource->readAllAsync(self::PART_SIZE);
        $size = Str\length($first);
        if ($limit is nonnull && $size > $limit)
            throw new \Hacklar\HttpError(413, 'File is too large');
        if ($size < self::PART_SIZE) {
            await $this->write($path, $first);
            return true;
        }
        $created = await $this->http->request(
            'POST',
            $url.'?uploads=',
            dict['Content-Type' => 'application/octet-stream'],
            '',
        );
        $xml = self::document($created);
        $id = '';
        foreach ($xml->getElementsByTagName('UploadId') as $node)
            $id = $node->textContent;
        invariant($id !== '', 'S3 omitted the multipart upload ID');
        $query = '?uploadId='.\rawurlencode($id);
        try {
            $part = $first;
            $tags = vec[];
            for ($number = 1; $part !== ''; $number++) {
                invariant(
                    $number <= 10000,
                    'S3 multipart upload exceeds 10,000 parts',
                );
                $reply = await $this->http->request(
                    'PUT',
                    $url.$query.'&partNumber='.(string)$number,
                    dict[],
                    $part,
                );
                self::check($reply);
                $tag = ($reply['headers'] ?? dict[])['etag'][0] ?? '';
                invariant($tag !== '', 'S3 omitted the multipart ETag');
                $tags[] = '<Part><PartNumber>'.
                    (string)$number.
                    '</PartNumber><ETag>'.
                    \htmlspecialchars($tag, \ENT_QUOTES, 'UTF-8').
                    '</ETag></Part>';
                $part = await $resource->readAllAsync(self::PART_SIZE);
                $size += Str\length($part);
                if ($limit is nonnull && $size > $limit)
                    throw new \Hacklar\HttpError(413, 'File is too large');
            }
            $completed = await $this->http->request(
                'POST',
                $url.$query,
                dict['Content-Type' => 'application/xml'],
                '<CompleteMultipartUpload>'.
                Str\join($tags, '').
                '</CompleteMultipartUpload>',
            );
            invariant(
                self::document($completed)->documentElement->localName ===
                    'CompleteMultipartUploadResult',
                'S3 did not complete the multipart upload',
            );
        } catch (\Throwable $error) {
            try {
                $aborted = await $this->http
                    ->request('DELETE', $url.$query, dict[], null);
                if ($aborted['status'] !== 404) self::check($aborted);
            } catch (\Throwable $abortError) {
                throw new \RuntimeException(
                    'S3 failed to abort a multipart upload: '.
                    $abortError->getMessage(),
                    0,
                    $error is \Exception ? $error : null,
                );
            }
            throw $error;
        }
        return true;
    }

    private static function document(
        \Hacklar\ClientResponse $reply,
    ): \DOMDocument {
        self::check($reply);
        $xml = new \DOMDocument();
        invariant(
            $xml->loadXML($reply['body'], \LIBXML_NONET),
            'Invalid S3 XML response',
        );
        return $xml;
    }

    public function writeMissingStream(
        string $key,
        IO\ReadHandle $source,
    ): Awaitable<void> {
        return $this->conditionalUpload($key, $source);
    }

    private async function conditionalUpload(
        string $key,
        IO\ReadHandle $source,
    ): Awaitable<void> {
        using $temporary = File\temporary_file('lara-s3-upload-');
        $local = $temporary->getHandle();
        await \Hacklar\FileTransfer::pipe($source, $local);
        $local->seek(0);
        $headers = dict[
            'Content-Type' => 'application/octet-stream',
            'If-None-Match' => '*',
        ];
        $client = $this->http;
        if ($client is \Hacklar\CurlClient)
            $reply = await $client->upload($this->url($key), $headers, $local);
        else
            $reply = await $client->request(
                'PUT',
                $this->url($key),
                $headers,
                await $local->readAllAsync(),
            );
        if ($reply['status'] !== 412) self::check($reply);
    }

    public async function copyObject(
        string $source,
        string $destination,
    ): Awaitable<void> {
        $from = '/'.
            $this->bucket.
            Str\strip_prefix($this->url($source), $this->base());
        $response = await $this->http->request(
            'PUT',
            $this->url($destination),
            dict['x-amz-copy-source' => $from],
            '',
        );
        invariant(
            self::document($response)->documentElement->localName ===
                'CopyObjectResult',
            'S3 copy failed',
        );
    }
    public async function read(string $location): Awaitable<?string> {
        $response = await $this->http
            ->request('GET', $this->url($location), dict[], null);
        if ($response['status'] === 404) return null;
        self::check($response);
        return $response['body'];
    }
    public async function write(
        string $location,
        string $contents,
    ): Awaitable<void> {
        $response = await $this->http->request(
            'PUT',
            $this->url($location),
            dict['Content-Type' => 'application/octet-stream'],
            $contents,
        );
        self::check($response);
    }
    public async function writeMissing(
        string $key,
        string $contents,
    ): Awaitable<void> {
        $response = await $this->http->request(
            'PUT',
            $this->url($key),
            dict['If-None-Match' => '*'],
            $contents,
        );
        if ($response['status'] !== 412) self::check($response);
    }
    public async function delete(string $paths): Awaitable<bool> {
        $response = await $this->http
            ->request('DELETE', $this->url($paths), dict[], null);
        self::check($response);
        return true;
    }
}
