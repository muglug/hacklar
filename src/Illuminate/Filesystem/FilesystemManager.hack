namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Contracts\Filesystem\{Cloud, Factory, Filesystem};

// A disk's configuration: an item of filesystems.disks.
type DiskConfig = dict<string, mixed>;

// A custom driver creator, given the manager and the disk config.
type DiskDriverCreator = (function(FilesystemManager, DiskConfig): Filesystem);

/**
 * Laravel's Illuminate\Filesystem\FilesystemManager. Disks are added by
 * name with a factory (add()), or built from a config array (build(), and
 * FilesystemServiceProvider adds each configured disk this way). The local
 * and s3 drivers are ported, and extend() registers other drivers. A disk
 * may be mounted at a public path, served by publicResponse(). A scoped
 * disk builds its parent disk's config again with the prefix appended; a
 * parent named by string is resolved and its config read back. Left out:
 * the ftp, sftp and read-through drivers (no Flysystem adapters),
 * Laravel's "serve" option for local temporary URLs, and __call
 * forwarding to the default disk.
 */
final class FilesystemManager implements Factory {
    private dict<string, \Hacklar\DiskFactory> $factories = dict[];
    // The registered custom driver creators.
    private dict<string, DiskDriverCreator> $customCreators = dict[];
    private dict<string, \Illuminate\Contracts\Filesystem\Filesystem> $disks =
        dict[];
    private dict<string, string> $mounts = dict[];
    private keyset<string> $resolving = keyset[];

    public function __construct(
        private string $default,
        private string $origin,
        private string $cloud = 's3',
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

    protected function get(
        ?string $name = null,
    ): \Illuminate\Contracts\Filesystem\Filesystem {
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

    // Get a filesystem instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function drive(?string $name = null): Filesystem {
        return $this->disk($name);
    }

    // Get a filesystem instance.
    public function disk(?string $name = null): Filesystem {
        return $this->get($name);
    }

    // Get a default cloud filesystem instance.
    public function cloud(): Cloud {
        $disk = $this->get($this->getDefaultCloudDriver());
        invariant($disk is Cloud, 'The default cloud disk has no URLs');
        return $disk;
    }

    // Build an on-demand disk.
    public function build(DiskConfig $config): Filesystem {
        return $this->resolve('ondemand', $config);
    }

    // Resolve the given disk from its config.
    protected function resolve(string $name, DiskConfig $config): Filesystem {
        $driver = $config['driver'] ?? null;
        if (!($driver is string) || $driver === '')
            throw new \InvalidArgumentException(
                'Disk ['.$name.'] does not have a configured driver.',
            );
        if (C\contains_key($this->customCreators, $driver))
            return $this->callCustomCreator($config);
        switch ($driver) {
            case 'local':
                return $this->createLocalDriver($config);
            case 's3':
                return $this->createS3Driver($config);
            case 'scoped':
                return $this->createScopedDriver($config);
            default:
                throw new \InvalidArgumentException(
                    'Driver ['.$driver.'] is not supported.',
                );
        }
    }

    // Call a custom driver creator.
    protected function callCustomCreator(DiskConfig $config): Filesystem {
        return $this->customCreators[(string)($config['driver'] ?? '')](
            $this,
            $config,
        );
    }

    // Create an instance of the local driver.
    public function createLocalDriver(DiskConfig $config): Filesystem {
        $root = $config['root'] ?? null;
        invariant($root is string && $root !== '', 'A local disk needs a root');
        if (!\is_dir($root)) \mkdir($root, 0755, true);
        return new LocalFilesystemAdapter($root, $config);
    }

    // Create an instance of the Amazon S3 driver.
    public function createS3Driver(DiskConfig $config): Filesystem {
        $string = (string $key) ==> {
            $value = $config[$key] ?? null;
            return $value is string ? $value : '';
        };
        $region = $string('region');
        $pathStyle = ($config['use_path_style_endpoint'] ?? false) === true;
        $endpoint = Str\trim_right($string('endpoint'), '/');
        // Without an endpoint, AWS's: virtual-hosted unless path style.
        if ($endpoint === '')
            $endpoint = 'https://'.
                ($pathStyle ? '' : $string('bucket').'.').
                's3.'.
                ($region === '' ? 'us-east-1' : $region).
                '.amazonaws.com';
        $sign = shape(
            'origin' => $endpoint,
            'region' => $region === '' ? 'us-east-1' : $region,
            'service' => 's3',
        );
        if ($string('key') !== '') {
            $sign['access_key'] = $string('key');
            $sign['secret'] = $string('secret');
            if ($string('token') !== '') $sign['token'] = $string('token');
        }
        $url = $string('url');
        return new AwsS3V3Adapter(
            new \Hacklar\CurlClient($sign),
            $endpoint,
            $string('bucket'),
            $sign,
            $pathStyle,
            $url,
            ($config['visibility'] ?? 'private') !== 'public',
            $config,
        );
    }

    // Create a scoped driver: the parent disk with the prefix appended to
    // its own, and the scoped visibility and throw settings.
    public function createScopedDriver(DiskConfig $config): Filesystem {
        $disk = $config['disk'] ?? null;
        $prefix = $config['prefix'] ?? null;
        if ($disk is null || $disk === '' || $disk === dict[])
            throw new \InvalidArgumentException(
                'Scoped disk is missing "disk" configuration option.',
            );
        if (!($prefix is string) || $prefix === '')
            throw new \InvalidArgumentException(
                'Scoped disk is missing "prefix" configuration option.',
            );
        $parent = dict[];
        if ($disk is string) {
            $resolved = $this->disk($disk);
            if (!($resolved is FilesystemAdapter))
                throw new \InvalidArgumentException(
                    'Scoped disk ['.$disk.'] has no configuration to scope.',
                );
            $parent = $resolved->getConfig();
        } else if ($disk is dict<_, _>) {
            foreach ($disk as $key => $value)
                $parent[(string)$key] = $value;
        } else {
            throw new \InvalidArgumentException(
                'Scoped disk has an invalid "disk" configuration option.',
            );
        }
        $parentPrefix = $parent['prefix'] ?? null;
        if (!($parentPrefix is string) || $parentPrefix === '') {
            $parent['prefix'] = $prefix;
        } else {
            $separator = $parent['directory_separator'] ?? '/';
            $separator = $separator is string ? $separator : '/';
            $parent['prefix'] = Str\trim_right($parentPrefix, $separator).
                $separator.
                Str\trim_left($prefix, $separator);
        }
        foreach (vec['visibility', 'throw'] as $key) {
            if (($config[$key] ?? null) is nonnull)
                $parent[$key] = $config[$key];
        }
        return $this->build($parent);
    }

    // Set the given disk instance.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function set(string $name, Filesystem $disk): this {
        $this->disks[$name] = $disk;
        if (!C\contains_key($this->factories, $name))
            $this->factories[$name] = $_ ==> $disk;
        return $this;
    }

    // Get the default driver name.
    public function getDefaultDriver(): string {
        return $this->default;
    }

    // Get the default cloud driver name.
    public function getDefaultCloudDriver(): string {
        return $this->cloud;
    }

    // Unset the given disk instances.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function forgetDisk(
        \HackCompat\Filesystem\StoragePaths $disk,
    ): this {
        foreach (($disk is string ? vec[$disk] : $disk) as $name)
            unset($this->disks[$name]);
        return $this;
    }

    // Disconnect the given disk and remove from local cache.
    public function purge(?string $name = null): void {
        unset($this->disks[$name ?? $this->default]);
    }

    // Register a custom driver creator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function extend(string $driver, DiskDriverCreator $callback): this {
        $this->customCreators[$driver] = $callback;
        return $this;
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
            $disk = await $disk->readerFor($key);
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
            return new \Illuminate\Http\Response('', 200, $headers);
        }
        invariant($source is nonnull, 'Expected a mounted file handle');
        return \Illuminate\Http\Response::fromHandle($source, $headers);
    }
}
