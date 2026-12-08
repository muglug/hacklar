namespace App;

use namespace HH\Lib\Str;
use namespace Hacklar;

function storageDisks(): \Illuminate\Filesystem\FilesystemManager {
    $disks = new \Illuminate\Filesystem\FilesystemManager(
        setting('FILESYSTEM_DISK', 'local'),
        setting('APP_URL', 'http://localhost:8080'),
    );
    $disks->add(
        'local',
        $_ ==> storageLocal(
            setting('STORAGE_ROOT', \sys_get_temp_dir().'/larahack-storage'),
        ),
    );
    $mount = setting('FILESYSTEM_PUBLIC_MOUNT', '/storage');
    $disks->add(
        'public',
        $_ ==> storageLocal(
            setting('FILESYSTEM_PUBLIC_ROOT', __DIR__.'/public/storage'),
        ),
        $mount === '' ? null : $mount,
    );
    $disks->add('s3', $_ ==> storageS3());
    $disks->add('read-through', $registry ==> {
        $primary = $registry->disk(setting('FILESYSTEM_PRIMARY', 's3'));
        $fallback = $registry->disk(setting('FILESYSTEM_FALLBACK', 'local'));
        invariant(
            $primary is Hacklar\ConditionalDisk,
            'Primary disk must support conditional promotion',
        );
        invariant(
            \spl_object_hash($primary) !== \spl_object_hash($fallback),
            'Select two different storage disks',
        );
        return new \Illuminate\Filesystem\ReadThroughFilesystemAdapter(
            $primary,
            $fallback,
            Hacklar\Promotion::assert(
                setting('FILESYSTEM_PROMOTION', 'best-effort'),
            ),
            logger(),
        );
    });
    $disks->withCloud(setting('LARAVEL_CLOUD_DISK_CONFIG', ''));
    return $disks;
}

function storageLocal(
    string $root,
): \Illuminate\Filesystem\LocalFilesystemAdapter {
    if (!\is_dir($root))
        invariant(
            \mkdir($root, 0700, true) || \is_dir($root),
            'Cannot create storage root',
        );
    return new \Illuminate\Filesystem\LocalFilesystemAdapter($root);
}

function storageS3(): \Illuminate\Filesystem\AwsS3V3Adapter {
    $region = awsRegion();
    $bucket = setting('AWS_BUCKET', '');
    $custom = setting('AWS_ENDPOINT', '');
    $endpoint = $custom === ''
        ? 'https://s3.'.$region.'.amazonaws.com'
        : Str\trim_right($custom, '/');
    // Existing custom endpoints default to path-style URLs. Standard AWS
    // endpoints use virtual-hosted buckets unless configured otherwise.
    $pathStyle = \Illuminate\Support\Env::flag(
        'AWS_USE_PATH_STYLE_ENDPOINT',
        $custom !== '' || Str\contains($bucket, '.'),
    );
    if (!$pathStyle) {
        $parts = Str\split($endpoint, '://', 2);
        $endpoint = $parts[0].'://'.$bucket.'.'.($parts[1] ?? '');
    }
    $sign = awsCredentials($endpoint, $region, 's3');
    return new \Illuminate\Filesystem\AwsS3V3Adapter(
        new Hacklar\CurlClient($sign),
        $endpoint,
        $bucket,
        $sign,
        $pathStyle,
        setting('AWS_URL', ''),
    );
}

function storageDisk(
    \Illuminate\Filesystem\FilesystemManager $disks,
    ?string $name = null,
): \Illuminate\Contracts\Filesystem\Filesystem {
    $disk = $disks->disk($name);
    return setting('FILESYSTEM_ENCRYPT', '0') === '1'
        ? new Hacklar\EncryptedDisk(
            $disk,
            \Hacklar\EncryptionConfig::configured(),
        )
        : $disk;
}

function disk(
    ?string $name = null,
): \Illuminate\Contracts\Filesystem\Filesystem {
    return storageDisk(storageDisks(), $name);
}
