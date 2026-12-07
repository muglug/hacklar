namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use type Illuminate\Filesystem\LocalFilesystemAdapter;

<<__EntryPoint>>
async function filesystem_adapter_test(): Awaitable<void> {
    $root = \sys_get_temp_dir().'/lara-disk-'.\bin2hex(\random_bytes(6));
    \mkdir($root, 0700);
    try {
        $disk = new LocalFilesystemAdapter($root);
        $empty = await $disk->assertEmpty();
        await $disk->write('notes/a.txt', 'alpha');
        await $disk->write('data.json', '{"n":1,"list":[1,2]}');
        $existing = await $disk->exists('notes/a.txt');
        $directory = await $disk->exists('notes');
        $absent = await $disk->missing('notes/b.txt');
        $fileAbsent = await $disk->fileMissing('notes');
        $directoryAbsent = await $disk->directoryMissing('other');
        $size = await $disk->size('notes/a.txt');
        $modified = await $disk->lastModified('notes/a.txt');
        $type = await $disk->mimeType('notes/a.txt');
        $json = await $disk->json('data.json', 0);
        $noJson = await $disk->json('missing.json', \JSON_BIGINT_AS_STRING);
        $md5 = await $disk->checksum('notes/a.txt', dict[]);
        $sha = await $disk->checksum(
            'notes/a.txt',
            dict['checksum_algo' => 'sha256'],
        );
        invariant(
            $existing &&
                $directory &&
                $absent &&
                $fileAbsent &&
                $directoryAbsent &&
                $size === 5 &&
                $modified > 0 &&
                $type is nonnull &&
                ($json['n'] ?? null) === 1 &&
                $noJson is null &&
                $md5 === \md5('alpha') &&
                $sha === \hash('sha256', 'alpha'),
            'Existence, metadata, JSON and checksums read through the disk',
        );

        $appended = await $disk->append('notes/a.txt', 'omega', "\n");
        $prepended = await $disk->prepend('notes/a.txt', 'start', ' | ');
        $created = await $disk->append('notes/new.txt', 'only', "\n");
        $first = await $disk->prepend('notes/first.txt', 'only', "\n");
        $copied = await $disk->copy('notes/a.txt', 'copy/a.txt');
        $moved = await $disk->move('notes/new.txt', 'moved/new.txt');
        $missingCopy = await $disk->copy('nowhere.txt', 'copy/b.txt');
        $files = await $disk->allFiles();
        $notes = await $disk->allFiles('notes');
        $directories = await $disk->allDirectories(null);
        $chained =
            await $disk->assertExists('copy/a.txt', "start | alpha\nomega");
        await $disk->assertExists(vec['moved/new.txt', 'notes'], null);
        $gone = await $disk->assertMissing(vec['notes/new.txt']);
        $neverCopied = await $disk->assertMissing('copy/b.txt');
        $counted = await $disk->assertCount('notes', 2, false);
        await $disk->makeDirectory('empty');
        $emptyDirectory = await $disk->assertDirectoryEmpty('empty');
        $failed = false;
        try {
            await $disk->assertMissing('copy/a.txt');
        } catch (\HH\InvariantException $_) {
            $failed = true;
        }
        $inline = await $disk->response('notes/a.txt', null, dict[], 'inline');
        $download = await $disk->download(
            'notes/a.txt',
            'résumé "1".txt',
            dict['X-Extra' => 'yes'],
        );
        $missingFile = null;
        try {
            await $disk->download('nowhere.txt', null, dict[]);
        } catch (\Hacklar\HttpError $error) {
            $missingFile = $error->status;
        }
        invariant(
            $inline->body === "start | alpha\nomega" &&
                ($inline->headers['Content-Disposition'] ?? '') ===
                    'inline; filename="a.txt"' &&
                ($inline->headers['Content-Length'] ?? '') === '19' &&
                ($download->headers['Content-Disposition'] ?? '') ===
                    'attachment; filename="rsum 1.txt"; filename*=utf-8\'\'r%C3%A9sum%C3%A9%20%221%22.txt' &&
                ($download->headers['X-Extra'] ?? '') === 'yes' &&
                $missingFile === 404,
            'File responses set the type, length and disposition',
        );
        $unknown = null;
        try {
            await $disk->size('nowhere.txt');
        } catch (\Hacklar\StoragePathError $error) {
            $unknown = $error->getMessage();
        }
        invariant(
            $copied &&
                $moved &&
                $appended &&
                $prepended &&
                $created &&
                $first &&
                $empty === $disk &&
                $gone === $disk &&
                $neverCopied === $disk &&
                $counted === $disk &&
                $emptyDirectory === $disk &&
                !$missingCopy &&
                $chained === $disk &&
                C\count($files) === 5 &&
                $notes === vec['notes/a.txt', 'notes/first.txt'] &&
                C\count($directories) >= 3 &&
                $failed &&
                Str\contains($unknown ?? '', 'nowhere.txt'),
            'Writes, copies, moves, listings and assertions behave as in Laravel',
        );
    } finally {
        \shell_exec('rm -rf '.\escapeshellarg($root));
    }
    echo "Filesystem adapter methods passed\n";
}
