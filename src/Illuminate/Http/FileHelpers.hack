namespace Illuminate\Http;

use namespace HH\Lib\Str;

/**
 * Laravel's FileHelpers: the path, extension, hash name and image
 * dimensions of a file. Laravel's trait sits on Symfony's File, which
 * supplies getRealPath() and guessExtension(); the using class declares
 * them here. dimensions() returns the width and height, or null for a file
 * that is not an image (Laravel returns getimagesize()'s whole array).
 */
trait FileHelpers {
    // The cache copy of the file's hash name.
    protected ?string $hashName = null;

    // The absolute path of the file (Symfony's SplFileInfo method).
    abstract public function getRealPath(): string;

    // The extension for the file's detected MIME type, if any.
    abstract public function guessExtension(): ?string;

    // Get the fully-qualified path to the file.
    public function path(): string {
        return $this->getRealPath();
    }

    // Get the file's extension.
    public function extension(): ?string {
        return $this->guessExtension();
    }

    // Get a filename for the file: a random name with the extension for
    // the file's type, under the given directory; the same name each time
    // for one file.
    public function hashName(?string $path = null): string {
        $directory =
            $path is null || $path === '' ? '' : Str\trim_right($path, '/').'/';
        $hash = $this->hashName ?? \Illuminate\Support\Str::random(40);
        $this->hashName = $hash;
        $extension = $this->guessExtension();
        return $directory.$hash.($extension is null ? '' : '.'.$extension);
    }

    // Get the dimensions of the image (if applicable). Laravel suppresses
    // getimagesize()'s read error; Hack has no @, so a missing or empty
    // file is not read.
    public function dimensions(): ?(int, int) {
        $path = $this->getRealPath();
        if (!\is_file($path) || \filesize($path) === 0) return null;
        $info = self::readImageSize($path);
        if (!($info is dict<_, _>)) return null;
        $width = $info[0] ?? null;
        $height = $info[1] ?? null;
        return $width is int && $height is int ? tuple($width, $height) : null;
    }

    private static function readImageSize(string $path): mixed {
        $_extra = null;
        return \getimagesize($path, inout $_extra);
    }
}
