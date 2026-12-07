<<file: __EnableUnstableFeatures('recursive_case_types')>>

namespace Illuminate\Http;

use namespace HH\Lib\{C, Dict, File, SecureRandom, Str};

case type UploadedFileTree = UploadedFile
    | dict<arraykey, UploadedFileTree>
    | vec<UploadedFileTree>;

// Laravel's UploadedFile extends Symfony's; this takes Symfony's
// constructor. The client's name keeps any path it sent, with backslashes
// read as slashes, and getClientOriginalName() is its last segment. A
// file made in test mode skips the is_uploaded_file() check.
final class UploadedFile {
    private string $originalName;
    private string $originalPath;
    private int $error;
    private ?string $hashName = null;

    // Symfony keeps the client's MIME type for getClientMimeType(), which
    // is not ported.
    public function __construct(
        private string $path,
        string $originalName,
        ?string $_mimeType = null,
        ?int $error = null,
        private bool $test = false,
    ) {
        $this->originalPath = Str\replace($originalName, '\\', '/');
        $slash = Str\search_last($this->originalPath, '/');
        $this->originalName = $slash is null
            ? $this->originalPath
            : Str\slice($this->originalPath, $slash + 1);
        $this->error = $error ?? \UPLOAD_ERR_OK;
    }

    // HHVM represents nested multipart fields as parallel name, path, and
    // error trees. Preserve the indexes in the same dot paths as validation.
    public static function collect(
        dict<arraykey, mixed> $files,
        string $field,
    ): dict<string, \Illuminate\Http\UploadedFile> {
        return self::flatten($field, self::convert($files[$field] ?? null));
    }

    public static function convert(mixed $data): ?UploadedFileTree {
        if (!($data is dict<_, _>)) return null;
        return self::walk(
            $data['name'] ?? null,
            $data['tmp_name'] ?? null,
            $data['error'] ?? null,
        );
    }

    public static function flatten(
        string $field,
        ?UploadedFileTree $file,
    ): dict<string, UploadedFile> {
        if ($file is UploadedFile) return dict[$field => $file];
        $out = dict[];
        if ($file is dict<_, _> || $file is vec<_>) {
            foreach ($file as $key => $child) {
                $out = Dict\merge(
                    $out,
                    self::flatten($field.'.'.(string)$key, $child),
                );
            }
        }
        return $out;
    }

    private static function walk(
        mixed $names,
        mixed $paths,
        mixed $errors,
    ): ?UploadedFileTree {
        if ($errors is dict<_, _> || $errors is vec<_>) {
            $names = $names is vec<_> || $names is dict<_, _>
                ? dict($names)
                : dict[];
            $paths = $paths is vec<_> || $paths is dict<_, _>
                ? dict($paths)
                : dict[];
            $out = dict[];
            foreach ($errors as $key => $value) {
                $file = self::walk(
                    $names[$key] ?? null,
                    $paths[$key] ?? null,
                    $value,
                );
                if ($file is nonnull) $out[$key] = $file;
            }
            return
                $errors is vec<_> && \HH\is_list_like($out) ? vec($out) : $out;
        }
        if ($errors === \UPLOAD_ERR_NO_FILE) return null;
        if (
            $errors === \UPLOAD_ERR_INI_SIZE ||
            $errors === \UPLOAD_ERR_FORM_SIZE
        )
            throw new \Hacklar\HttpError(413, 'Uploaded file is too large');
        if (
            $errors !== \UPLOAD_ERR_OK ||
            !($paths is string) ||
            !($names is string) ||
            !\is_uploaded_file($paths)
        ) throw new \Hacklar\HttpError(422, 'Incomplete upload');
        return new UploadedFile($paths, $names);
    }

    const dict<string, string> MIME_EXTENSIONS = dict[
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/gif' => 'gif',
        'image/bmp' => 'bmp',
        'image/x-ms-bmp' => 'bmp',
        'image/webp' => 'webp',
        'image/avif' => 'avif',
        'image/heic' => 'heic',
        'image/heif' => 'heif',
        'image/svg+xml' => 'svg',
        'image/svg' => 'svg',
        'text/plain' => 'txt',
        'text/csv' => 'csv',
        'text/html' => 'html',
        'application/json' => 'json',
        'application/pdf' => 'pdf',
        'application/zip' => 'zip',
        'application/xml' => 'xml',
        'text/xml' => 'xml',
        'text/x-php' => 'php',
        'application/x-php' => 'php',
    ];

    public function getClientOriginalName(): string {
        return $this->originalName;
    }

    public function getClientOriginalPath(): string {
        return $this->originalPath;
    }

    public function isValid(): bool {
        return $this->error === \UPLOAD_ERR_OK &&
            ($this->test || \is_uploaded_file($this->path));
    }

    public function path(): string {
        return $this->path;
    }

    // A random file name with the extension for the file's type, under
    // the given directory; the same name each time for one file.
    public function hashName(?string $path = null): string {
        $directory =
            $path is null || $path === '' ? '' : Str\trim_right($path, '/').'/';
        $hash = $this->hashName ??
            Str\slice(
                Str\replace_every(
                    \base64_encode(SecureRandom\string(60)),
                    dict['/' => '', '+' => '', '=' => ''],
                ),
                0,
                40,
            );
        $this->hashName = $hash;
        $extension = $this->guessExtension();
        return $directory.$hash.($extension is null ? '' : '.'.$extension);
    }

    // The extension of the name the client sent, lowercased.
    public function getClientOriginalExtension(): string {
        $dot = Str\search_last($this->originalName, '.');
        return $dot is null ? '' : Str\slice($this->originalName, $dot + 1);
    }

    public function clientExtension(): string {
        return Str\lowercase($this->getClientOriginalExtension());
    }

    // The extension implied by the file's detected MIME type.
    public function guessExtension(): ?string {
        return self::MIME_EXTENSIONS[$this->getMimeType()] ?? null;
    }

    public function extension(): ?string {
        return $this->guessExtension();
    }

    public function getSize(): int {
        $size = \filesize($this->path);
        invariant($size is int && $size >= 0, 'Cannot read file size');
        return $size;
    }

    // The width and height of an image, or null for other files.
    public function dimensions(): ?(int, int) {
        $info = $this->imageInfo();
        if (!($info is dict<_, _>)) return null;
        $width = $info[0] ?? null;
        $height = $info[1] ?? null;
        return $width is int && $height is int ? tuple($width, $height) : null;
    }

    public function getMimeType(): string {
        $info = \finfo_open(\FILEINFO_MIME_TYPE) as resource;
        try {
            return \finfo_file($info, $this->path);
        } finally {
            \finfo_close($info);
        }
    }
    // The file's contents. Laravel reads the whole file; a byte limit
    // also rejects larger files with a 413.
    public function get(?int $maxBytes = null): string {
        if (!$this->isValid())
            throw new \RuntimeException(
                'File does not exist at path '.$this->path.'.',
            );
        $size = $this->getSize();
        if ($maxBytes is nonnull) {
            invariant($maxBytes > 0, 'Expected a positive upload byte limit');
            if ($size > $maxBytes)
                throw new \Hacklar\HttpError(413, 'Uploaded file is too large');
        }
        $bytes = \file_get_contents($this->path);
        invariant(
            $bytes is string && Str\length($bytes) === $size,
            'Incomplete upload',
        );
        return $bytes;
    }
    private function imageInfo(): mixed {
        $_extra = null;
        return \getimagesize($this->path, inout $_extra);
    }
    public function image(
        int $maxWidth,
        int $maxHeight,
        int $maxPixels,
    ): (int, int) {
        $info = $this->imageInfo();
        if (!($info is dict<_, _>))
            throw new \Hacklar\HttpError(422, 'Expected an image');
        $width = $info[0] ?? null;
        $height = $info[1] ?? null;
        if (
            !($width is int) ||
            !($height is int) ||
            $width < 1 ||
            $height < 1 ||
            $width > $maxWidth ||
            $height > $maxHeight ||
            $width > \HH\Lib\Math\int_div($maxPixels, $height)
        )
            throw new \Hacklar\HttpError(
                422,
                'Image dimensions exceed the allowed size',
            );
        return tuple($width, $height);
    }
    public async function store(
        \Hacklar\StorageDisk $disk,
        int $limit,
        dict<string, string> $extensions,
    ): Awaitable<string> {
        if ($this->getSize() > $limit)
            throw new \Hacklar\HttpError(413, 'Uploaded file is too large');
        $ext = $extensions[$this->getMimeType()] ?? null;
        if ($ext is null)
            throw new \Hacklar\HttpError(422, 'Unsupported file type');
        invariant(
            \HH\Lib\Regex\matches($ext, re'/^[a-z0-9]{1,12}$/D'),
            'Invalid configured extension',
        );
        $key = \bin2hex(SecureRandom\string(24)).'.'.$ext;
        if ($disk is \Hacklar\EncryptedDisk)
            await $disk->write($key, $this->get($limit));
        else {
            $source = File\open_read_only($this->path);
            using ($source->closeWhenDisposed()) {
                await $disk->writeStream($key, $source, $limit);
            }
        }
        return $key;
    }
}
