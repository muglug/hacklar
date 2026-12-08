# File storage

## Local disks

For local file storage, point `STORAGE_ROOT` at an existing application-owned directory. Run `storage:put KEY VALUE` or `storage:get KEY` through the CLI. Use `App\disk("public")` for the separate `FILESYSTEM_PUBLIC_ROOT` directory. To migrate between disks, set `FILESYSTEM_DISK=read-through`, `FILESYSTEM_PRIMARY` and `FILESYSTEM_FALLBACK` to distinct disk names. Reads promote missing objects with a conditional write, writes go to the primary, and deletes clear both. Set `FILESYSTEM_PROMOTION` to `best-effort`, `required` or `never`. Each local write publishes a temporary file with a same-directory rename. Keys can include nested directories. Each path segment must begin with a letter or digit and may contain letters, digits, dots, underscores and hyphens.

## S3

Set `FILESYSTEM_DISK=s3` and `AWS_BUCKET`. S3, SQS, and SES use a shared AWS credential chain. It checks environment keys, profiles, profile credential processes, EKS web identity, ECS container credentials, and EC2 IMDSv2. Set `AWS_PROFILE` to select a profile. SSO and chained role profiles use the installed AWS CLI. The chain refreshes temporary credentials and resolves region from `AWS_REGION`, `AWS_DEFAULT_REGION`, or the selected profile. Presigned URLs expire by the credential's own deadline. To use an S3-compatible service, set `AWS_ENDPOINT` to its origin. The disk uses path-style bucket addressing and libcurl's AWS Signature Version 4 signer.

Use `storage:put KEY VALUE`, `storage:get KEY`, and `storage:delete KEY`, or resolve `StorageDisk` for binary-safe reads and writes. S3 keys may contain nested paths. Run `storage:stat KEY` for size, modification time, and content type. Use `storage:list [DIRECTORY] [--recursive]` to list keys. Use `storage:copy` or `storage:move` with source and destination keys. Select disks with `--from` and `--to`. Local copies publish atomically and same-disk S3 copies run on the storage server. Run `storage:write KEY [DISK]` to stream stdin and `storage:get KEY [DISK]` to stream to stdout. Use `storage:list --directories`, `storage:mkdir`, `storage:is-directory`, and `storage:rmdir` for directories. `StorageDisk::readStream` returns a caller-owned HSL handle. `writeStream` accepts a read handle and an optional size limit. Regular S3 uploads switch to multipart for larger objects. Encrypted storage retains the authenticated whole-object format. Tests can create a disposable `Testing\FakeDisk`. `StorageDisks::add` registers named lazy drivers and optional public mounts. Laravel Cloud can supply named disks and a default via `LARAVEL_CLOUD_DISK_CONFIG`. Use `storage:public-url KEY [DISK]` for a public URL and `storage:url KEY TTL [GET|PUT] --disk=DISK` for a disk-bound signed URL. The built-in public mount uses `FILESYSTEM_PUBLIC_MOUNT` and `FILESYSTEM_PUBLIC_ROOT`. S3 can use a public `AWS_URL` and virtual-hosted addressing. A missing object reads as null. Other service errors propagate to the caller.

## Temporary URLs

Use `storage:url KEY TTL_SECONDS [GET|PUT]` to issue a temporary download or upload URL for the configured disk. Plain S3 disks sign a direct bucket request with AWS Signature Version 4. Local and encrypted disks use distinct signed application routes for reads and writes so encrypted files pass through the cipher. App-mediated uploads default to a 10 MiB limit, configurable with `STORAGE_UPLOAD_LIMIT`. S3 signing supports session credentials and a maximum lifetime of seven days.

## Encrypted disks

Set `FILESYSTEM_ENCRYPT=1` to encrypt objects on the configured local or S3 disk. Enable it on a disk containing encrypted objects or on a fresh disk. Existing plaintext objects need a separate migration.

## Uploads

Authenticated clients can post the multipart field `document` to `/uploads` with their session and CSRF token. The example accepts text, PNG, JPEG and WebP up to 2 MiB. It checks the temporary file, detects the content type, validates image dimensions and stores the file under a random key on the configured disk. Nested upload fields are available through the request file collection. The upload checks and the home page's HTML metadata follow patterns from [Ted Huffman's site](https://github.com/muglug/tedhuffman.com).

## Images

`Illuminate\Image\ImageManager` loads an `Image` from bytes, a stream, base64, a path, a storage disk path, an upload or a URL. Loading is lazy: nothing is read until the bytes are needed. Each fluent method returns a new image: `cover`, `contain`, `crop`, `resize`, `scale`, `rotate`, `orient`, `blur`, `grayscale`, `sharpen`, the flips, `optimize`/`quality` and the `to*` format methods. Read the result with `toBytes`, `toBase64`, `toDataUri`, `dimensions`, `mimeType` or `dominantColor`, or write it with `await $image->storeAs($path, $name, $disk)`. The `gd` and `imagick` drivers are built in. Set the default with the `images.default` config key; `using('imagick')` changes the driver for one image. Register other drivers with `extend`, and custom transformations with `transformUsing`. In the pinned HHVM image, GD encodes JPEG, PNG and GIF, and Imagick also encodes BMP. Encoding to a format the driver lacks (WebP, AVIF, HEIC or JPEG XL there) throws an `ImageException`.

[Back to the documentation index](README.md)
