namespace Illuminate\Http\Testing;

use namespace HH\Lib\{C, Str};

// A kilobyte size, or the file's content.
case type FakeFileSize = int | string;

// Laravel's factory for fake uploads. Images are drawn with GD; HHVM's GD
// has no imagewebp or imagebmp, so those formats throw as Laravel does
// when the function is missing.
final class FileFactory {
    public function create(
        string $name,
        FakeFileSize $kilobytes = 0,
        ?string $mimeType = null,
    ): File {
        if ($kilobytes is string) {
            return $this->createWithContent($name, $kilobytes);
        }
        $file = new File($name, self::temporaryFile());
        $file->sizeToReport = $kilobytes * 1024;
        $file->mimeTypeToReport = $mimeType;
        return $file;
    }

    public function createWithContent(string $name, string $content): File {
        $temp = self::temporaryFile();
        \fwrite($temp, $content);
        $file = new File($name, $temp);
        $file->sizeToReport = (
            dict(\fstat($temp) as KeyedContainer<_, _>)['size'] ?? 0
        ) as int;
        return $file;
    }

    public function image(
        string $name,
        int $width = 10,
        int $height = 10,
    ): File {
        return new File(
            $name,
            $this->generateImage(
                $width,
                $height,
                \pathinfo($name, \PATHINFO_EXTENSION) as string,
            ),
        );
    }

    protected function generateImage(
        int $width,
        int $height,
        string $extension,
    ): resource {
        if (!\function_exists('imagecreatetruecolor')) {
            throw new \LogicException('GD extension is not installed.');
        }
        $extension = C\contains(
            keyset['jpeg', 'png', 'gif', 'webp', 'wbmp', 'bmp'],
            $extension,
        )
            ? Str\lowercase($extension)
            : 'jpeg';
        if ($extension === 'webp' || $extension === 'bmp') {
            throw new \LogicException(
                'image'.
                $extension.
                ' function is not defined and image cannot be generated.',
            );
        }
        $temp = self::temporaryFile();
        $image = \imagecreatetruecolor($width, $height) as resource;
        \ob_start();
        switch ($extension) {
            case 'png':
                \imagepng($image);
                break;
            case 'gif':
                \imagegif($image);
                break;
            case 'wbmp':
                \imagewbmp($image);
                break;
            default:
                \imagejpeg($image);
        }
        \fwrite($temp, \ob_get_clean() as string);
        return $temp;
    }

    // Laravel uses tmpfile(), whose file goes when the handle closes.
    // HHVM frees an object after its last use, which would remove the file
    // while a test still reads its path, so this file lasts until the
    // process ends.
    private static function temporaryFile(): resource {
        $path = \tempnam(\sys_get_temp_dir() as string, 'laravel-file');
        invariant($path is string, 'Cannot create a temporary file');
        \register_shutdown_function(() ==> {
            if (\is_file($path)) \unlink($path);
        });
        $temp = \fopen($path, 'w+b');
        invariant($temp is resource, 'Cannot open a temporary file');
        return $temp;
    }
}
