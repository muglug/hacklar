namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, Regex, Str, Vec};
final class FilesystemManager {
    private dict<string, \Hacklar\DiskFactory> $factories = dict[];
    private dict<string, \Hacklar\StorageDisk> $disks = dict[];
    private dict<string, string> $mounts = dict[];
    private keyset<string> $resolving = keyset[];

    public function __construct(
        private string $default,
        private string $origin,
    ) {
        invariant(
            Regex\matches(
                $origin,
                re'#^https?://(?:[A-Za-z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]+)?$#D',
            ),
            'Expected absolute application origin',
        );
    }

    public function add(
        string $name,
        \Hacklar\DiskFactory $open,
        ?string $publicMount = null,
    ): void {
        invariant(
            Regex\matches($name, re'/^[A-Za-z0-9_-]{1,80}$/D'),
            'Invalid disk name',
        );
        invariant(
            !C\contains_key($this->factories, $name),
            'Duplicate disk name',
        );
        if ($publicMount is nonnull) {
            invariant(
                Regex\matches(
                    $publicMount,
                    re'#^/[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*$#D',
                ),
                'Invalid storage mount',
            );
            invariant(
                !C\contains($this->mounts, $publicMount),
                'Duplicate storage mount',
            );
            $this->mounts[$name] = $publicMount;
        }
        $this->factories[$name] = $open;
    }

    public function get(?string $name = null): \Hacklar\StorageDisk {
        $name ??= $this->default;
        $existing = $this->disks[$name] ?? null;
        if ($existing is nonnull) return $existing;
        $factory = $this->factories[$name] ?? null;
        invariant($factory is nonnull, 'Unknown storage disk');
        invariant(
            !C\contains($this->resolving, $name),
            'Circular storage disk dependency',
        );
        $this->resolving[] = $name;
        try {
            $disk = $factory($this);
            $this->disks[$name] = $disk;
            return $disk;
        } finally {
            unset($this->resolving[$name]);
        }
    }

    public function withCloud(string $description): void {
        if ($description === '') return;
        $entries = self::cloudEntries($description);
        $defaults = 0;
        $definitions = dict[];
        foreach ($entries as $item) {
            invariant(
                $item is dict<_, _>,
                'Expected Laravel Cloud disk description',
            );
            $name = self::required($item, 'disk');
            invariant(
                Regex\matches($name, re'/^[A-Za-z0-9_-]{1,80}$/D'),
                'Invalid Laravel Cloud disk name',
            );
            $bucket = self::required($item, 'bucket');
            $endpoint = Str\trim_right(self::required($item, 'endpoint'), '/');
            $url = ($item['url'] ?? '') as string;
            $region = ($item['region'] ?? '') as string;
            $sign = shape(
                'origin' => $endpoint,
                'region' => $region === '' ? 'auto' : $region,
                'service' => 's3',
                'access_key' => self::required($item, 'access_key_id'),
                'secret' => self::required($item, 'access_key_secret'),
            );
            invariant(
                !C\contains_key($definitions, $name),
                'Duplicate Laravel Cloud disk',
            );
            $disk = new \Illuminate\Filesystem\AwsS3V3Adapter(
                new \Hacklar\CurlClient($sign),
                $endpoint,
                $bucket,
                $sign,
                true,
                $url,
                $url === '',
            );
            $definitions[$name] =
                tuple($disk, ($item['is_default'] ?? false) as bool);
            if (($item['is_default'] ?? false) === true) $defaults++;
        }
        invariant($defaults <= 1, 'Multiple default Laravel Cloud disks');
        foreach ($definitions as $name => list($disk, $default)) {
            unset($this->factories[$name]);
            unset($this->disks[$name]);
            unset($this->mounts[$name]);
            $this->add($name, $_ ==> $disk);
            if ($default) $this->default = $name;
        }
    }

    private static function cloudEntries(string $description): vec<mixed> {
        $list = \json_decode($description, true, 512, \JSON_FB_HACK_ARRAYS);
        invariant(
            $list is vec<_>,
            'Expected LARAVEL_CLOUD_DISK_CONFIG to describe a list of disks',
        );
        return $list;
    }

    private static function required(
        dict<arraykey, mixed> $item,
        string $field,
    ): string {
        $value = $item[$field] ?? null;
        invariant(
            $value is string && $value !== '',
            'Missing Laravel Cloud disk setting %s',
            $field,
        );
        return $value;
    }

    public async function publicUrl(
        string $key,
        ?string $name = null,
    ): Awaitable<string> {
        $disk = $this->get($name);
        while ($disk is \Illuminate\Filesystem\ReadThroughFilesystemAdapter)
            $disk = await $disk->sourceDisk($key);
        if ($disk is \Illuminate\Filesystem\AwsS3V3Adapter)
            return $disk->publicUrl($key);
        $identity = \spl_object_hash($disk);
        foreach ($this->mounts as $mounted => $base) {
            $local = $this->disks[$mounted] ?? null;
            if ($local is null || \spl_object_hash($local) !== $identity)
                continue;
            invariant(
                $local is \Illuminate\Filesystem\LocalFilesystemAdapter &&
                    \Illuminate\Filesystem\LocalFilesystemAdapter::validKey(
                        $key,
                    ),
                'Invalid local storage key',
            );
            return $this->origin.
                $base.
                '/'.
                Str\join(Vec\map(Str\split($key, '/'), \rawurlencode<>), '/');
        }
        invariant_violation('Storage disk has no public URL');
    }

    public async function publicResponse(
        \Illuminate\Http\Request $request,
    ): Awaitable<?\Illuminate\Http\Response> {
        if ($request->method !== 'GET' && $request->method !== 'HEAD')
            return null;
        $name = null;
        $match = '';
        foreach ($this->mounts as $disk => $mount) {
            $prefix = $mount.'/';
            if (
                Str\starts_with($request->path, $prefix) &&
                Str\length($prefix) > Str\length($match)
            ) {
                $name = $disk;
                $match = $prefix;
            }
        }
        if ($name is null) return null;
        $disk = $this->get($name);
        invariant(
            $disk is \Illuminate\Filesystem\LocalFilesystemAdapter,
            'Public mounts require a local disk',
        );
        $key = \rawurldecode(Str\strip_prefix($request->path, $match));
        if (!\Illuminate\Filesystem\LocalFilesystemAdapter::validKey($key))
            return null;
        try {
            $meta = await $disk->stat($key);
            if ($meta is null) return null;
            $source = null;
            if ($request->method === 'GET') {
                $source = await $disk->readStream($key);
                if ($source is null) return null;
            }
        } catch (\Hacklar\StoragePathError $_) {
            return null;
        }
        $type = $meta['type'];
        $inline = C\contains(
            keyset[
                'text/plain',
                'image/gif',
                'image/jpeg',
                'image/png',
                'image/webp',
                'image/avif',
                'audio/mpeg',
                'audio/ogg',
                'video/mp4',
                'video/webm',
            ],
            $type,
        ) &&
            !Regex\matches(
                Str\lowercase($key),
                re'/\.(?:html?|xhtml|svg|xml|m?js)$/D',
            );
        $headers = dict[
            'Content-Type' => $inline ? $type : 'application/octet-stream',
            'X-Content-Type-Options' => 'nosniff',
            'Content-Security-Policy' => "default-src 'none'; sandbox",
            'Cache-Control' => 'public, max-age=60',
        ];
        if (!$inline) $headers['Content-Disposition'] = 'attachment';
        if ($request->method === 'HEAD') {
            $headers['Content-Length'] = (string)$meta['size'];
            return new \Illuminate\Http\Response(200, '', $headers);
        }
        invariant($source is nonnull, 'Expected a mounted file handle');
        return \Illuminate\Http\Response::fromHandle($source, $headers);
    }
}
