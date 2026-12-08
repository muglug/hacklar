namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
async function s3_tests(): Awaitable<void> {
    invariant(
        \App\setting('FILESYSTEM_DISK', '') === 's3',
        'Expected S3 test disk',
    );
    $disk = \App\disk();
    $cloud = \App\storageDisks();
    $endpoint = \App\setting('AWS_ENDPOINT', '');
    $bucket = \App\setting('AWS_BUCKET', '');
    $credentials = dict[
        'endpoint' => $endpoint,
        'bucket' => $bucket,
        'region' => \App\awsRegion(),
        'access_key_id' => \App\setting('AWS_ACCESS_KEY_ID', ''),
        'access_key_secret' => \App\setting('AWS_SECRET_ACCESS_KEY', ''),
    ];
    $cloud->withCloud(
        \json_encode(vec[
            \HH\Lib\Dict\merge(
                $credentials,
                dict['disk' => 'cloud-private', 'is_default' => true],
            ),
            \HH\Lib\Dict\merge(
                $credentials,
                dict[
                    'disk' => 'public',
                    'url' => 'https://media.example.test/files',
                ],
            ),
        ]) as string,
    );
    invariant(
        (await $cloud->publicUrl('avatars/Bea +.txt', 'public')) ===
            'https://media.example.test/files/avatars/Bea%20%2B.txt',
        'Cloud public domain and key encoding',
    );
    try {
        await $cloud->publicUrl('secret');
        invariant_violation('Cloud private disk exposed a public URL');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'Private disk requires a temporary URL',
            'Private Cloud disks require signed access',
        );
    }
    invariant(
        await $cloud->publicResponse(
            new \Illuminate\Http\Request('GET', '/storage/avatars/Bea.jpg'),
        ) is null,
        'Cloud replacement removes local mount',
    );
    $cloudName = 'cloud-test-'.\Illuminate\Support\Str::uuid();
    $default = $cloud->disk();
    try {
        await $default->write($cloudName, 'Cloud disk works');
        invariant(
            await $disk->read($cloudName) === 'Cloud disk works',
            'Cloud config signs with injected credentials and chooses its default',
        );
    } finally {
        await $default->delete($cloudName);
    }
    $virtualHttp = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape('status' => 200, 'body' => '<CopyObjectResult/>'),
    );
    $virtual = new \Illuminate\Filesystem\AwsS3V3Adapter(
        $virtualHttp,
        'https://avatars.s3.example.test',
        'avatars',
        null,
        false,
    );
    await $virtual->copyObject('a/b.jpg', 'new.jpg');
    $copy = $virtualHttp->sent()[0];
    invariant(
        $copy['url'] === 'https://avatars.s3.example.test/new.jpg' &&
            ($copy['headers']['x-amz-copy-source'] ?? null) ===
                '/avatars/a/b.jpg',
        'Virtual hosted S3 omits the bucket in the request path and includes it in the copy source',
    );
    $id = \HH\Lib\SecureRandom\string(20, '0123456789abcdef');
    $folder = 'larahack-tests/'.$id;
    $key = $folder.'/a %+é.txt';
    invariant(await $disk->read($key) is null, 'Missing object');
    try {
        $bytesLarge = \HH\Lib\Str\repeat("\x00\xff\n", 3000000);
        await $disk->makeDirectory($folder.'/nested/empty');
        await $disk->writeStream(
            $folder.'/nested/large.bin',
            new \HH\Lib\IO\MemoryHandle($bytesLarge),
            10000000,
        );
        $conditional = $disk as \Illuminate\Filesystem\AwsS3V3Adapter;
        await $conditional->writeMissingStream(
            $folder.'/nested/single.bin',
            new \HH\Lib\IO\MemoryHandle('binary'),
        );
        await $conditional->writeMissingStream(
            $folder.'/nested/single.bin',
            new \HH\Lib\IO\MemoryHandle('replacement'),
        );
        invariant(
            await $disk->read($folder.'/nested/single.bin') === 'binary',
            'Conditional stream keeps existing bytes',
        );
        try {
            await $disk->writeStream(
                $folder.'/nested/single.bin',
                new \HH\Lib\IO\MemoryHandle($bytesLarge),
                8500000,
            );
            invariant_violation('Multipart size limit not enforced');
        } catch (Hacklar\HttpError $error) {
            invariant(
                $error->status === 413,
                'Multipart upload enforces the size limit',
            );
        }
        invariant(
            await $disk->read($folder.'/nested/single.bin') === 'binary',
            'Aborted multipart upload preserves prior object',
        );
        $stream = await $disk->readStream($folder.'/nested/large.bin');
        invariant($stream is nonnull, 'Streamed object exists');
        using ($stream->closeWhenDisposed()) {
            invariant(
                (await $stream->readAllAsync()) === $bytesLarge,
                'Streamed S3 round trip',
            );
        }
        invariant(
            await $disk->directoryExists($folder.'/nested'),
            'S3 detects a prefix as a directory',
        );
        invariant(
            await $disk->directories($folder, false) === vec[$folder.'/nested'],
            'S3 direct directory listing',
        );
        invariant(
            await $disk->directories($folder, true) ===
                vec[$folder.'/nested', $folder.'/nested/empty'],
            'S3 recursive directory listing includes empty markers',
        );
        await $disk->deleteDirectory($folder.'/nested');
        invariant(
            !await $disk->directoryExists($folder.'/nested'),
            'S3 recursive directory deletion',
        );
        $bytes = "\x00\xff test\r\n";
        await $disk->write($key, $bytes);
        invariant(
            await $disk->read($key) === $bytes,
            'Signed binary round trip',
        );
        $direct = $conditional;
        await $direct->writeMissing($key, 'must not replace');
        invariant(
            await $direct->read($key) === $bytes,
            'Conditional S3 promotion',
        );
        $metadata = await $disk->stat($key);
        invariant(
            ($metadata['size'] ?? -1) === \HH\Lib\Str\length($bytes),
            'S3 object size',
        );
        $listing = await $disk->files('larahack-tests/'.$id, false);
        invariant(
            $listing === vec[$key],
            'Expected %s in listing %s',
            $key,
            \json_encode($listing) as string,
        );
        try {
            await Hacklar\FileTransfer::copy($disk, $key, $disk, $key.'.copy');
            invariant(
                await $disk->read($key.'.copy') === $bytes,
                'S3 server-side copy',
            );
        } finally {
            await $disk->delete($key.'.copy');
        }
        $http = new Hacklar\CurlClient();
        $get = await $http->request(
            'GET',
            await $direct->temporaryUrl(
                $key,
                new \DateTimeImmutable('@'.(\time() + 180)),
            ),
            dict[],
            null,
        );
        invariant(
            $get['status'] === 200 && $get['body'] === $bytes,
            'Presigned read',
        );
        $put = await $http->request(
            'PUT',
            (
                await $direct->temporaryUploadUrl(
                    $key,
                    new \DateTimeImmutable('@'.(\time() + 180)),
                )
            )['url'],
            dict[],
            'update',
        );
        invariant($put['status'] === 200, 'Presigned upload');
        invariant(
            (await $disk->read($key)) === 'update',
            'Uploaded through temporary URL',
        );
        await $disk->write($key, '');
        invariant(await $disk->read($key) === '', 'Empty overwrite');
    } finally {
        await $disk->deleteDirectory($folder);
    }
    invariant(await $disk->read($key) is null, 'Object deleted');
    echo "S3 integration passed\n";
}
