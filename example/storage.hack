namespace App;

use namespace HH\Lib\Str;
use namespace Lara;

function storageDisks(): Lara\StorageDisks {
  $disks = new Lara\StorageDisks(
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
    $primary = $registry->get(setting('FILESYSTEM_PRIMARY', 's3'));
    $fallback = $registry->get(setting('FILESYSTEM_FALLBACK', 'local'));
    invariant(
      $primary is Lara\ConditionalDisk,
      'Primary disk must support conditional promotion',
    );
    invariant(
      \spl_object_hash($primary) !== \spl_object_hash($fallback),
      'Select two different storage disks',
    );
    return new Lara\ReadThroughDisk(
      $primary,
      $fallback,
      Lara\Promotion::assert(setting('FILESYSTEM_PROMOTION', 'best-effort')),
      logger(),
    );
  });
  $disks->withCloud(setting('LARAVEL_CLOUD_DISK_CONFIG', ''));
  return $disks;
}

function storageLocal(string $root): Lara\LocalDisk {
  if (!\is_dir($root))
    invariant(
      \mkdir($root, 0700, true) || \is_dir($root),
      'Cannot create storage root',
    );
  return new Lara\LocalDisk($root);
}

function storageS3(): Lara\S3Disk {
  $region = awsRegion();
  $bucket = setting('AWS_BUCKET', '');
  $custom = setting('AWS_ENDPOINT', '');
  $endpoint = $custom === ''
    ? 'https://s3.'.$region.'.amazonaws.com'
    : Str\trim_right($custom, '/');
  // Existing custom endpoints default to path-style URLs. Standard AWS
  // endpoints use virtual-hosted buckets unless configured otherwise.
  $pathStyle = Lara\Environment::flag(
    'AWS_USE_PATH_STYLE_ENDPOINT',
    $custom !== '' || Str\contains($bucket, '.'),
  );
  if (!$pathStyle) {
    $parts = Str\split($endpoint, '://', 2);
    $endpoint = $parts[0].'://'.$bucket.'.'.($parts[1] ?? '');
  }
  $sign = awsCredentials($endpoint, $region, 's3');
  return new Lara\S3Disk(
    new Lara\CurlClient($sign),
    $endpoint,
    $bucket,
    $sign,
    $pathStyle,
    setting('AWS_URL', ''),
  );
}

function storageDisk(
  Lara\StorageDisks $disks,
  ?string $name = null,
): Lara\StorageDisk {
  $disk = $disks->get($name);
  return setting('FILESYSTEM_ENCRYPT', '0') === '1'
    ? new Lara\EncryptedDisk($disk, Lara\Encrypter::configured())
    : $disk;
}

function disk(?string $name = null): Lara\StorageDisk {
  return storageDisk(storageDisks(), $name);
}
