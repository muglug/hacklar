namespace HackCompat\Http;

use namespace HH\Lib\Str;

/**
 * Symfony's File::move() and UploadedFile::move(), which Laravel's File
 * and UploadedFile inherit: the target directory is created when missing,
 * the file keeps the given name's last segment (or its own base name), and
 * it gets the default file mode for the umask.
 */
abstract final class FileMover {
    // Move a file into the directory, as an uploaded file through
    // move_uploaded_file(), and return the path it now has.
    public static function move(
        string $from,
        string $directory,
        ?string $name,
        bool $uploaded,
    ): string {
        $target = self::target($directory, $name ?? \basename($from));
        $moved = $uploaded
            ? \move_uploaded_file($from, $target)
            : \rename($from, $target);
        if (!$moved) {
            $last = \error_get_last();
            $error = $last is KeyedContainer<_, _> ? dict($last) : dict[];
            throw new FileException(Str\format(
                'Could not move the file "%s" to "%s" (%s).',
                $from,
                $target,
                Str\trim((string)($error['message'] ?? 'unknown error')),
            ));
        }
        \chmod($target, 0666 & ~\umask());
        return $target;
    }

    private static function target(string $directory, string $name): string {
        if (!\is_dir($directory)) {
            if (!\mkdir($directory, 0777, true) && !\is_dir($directory))
                throw new FileException(
                    Str\format(
                        'Unable to create the "%s" directory.',
                        $directory,
                    ),
                );
        } else if (!\is_writable($directory)) {
            throw new FileException(
                Str\format(
                    'Unable to write in the "%s" directory.',
                    $directory,
                ),
            );
        }
        $name = Str\replace($name, '\\', '/');
        $slash = Str\search_last($name, '/');
        if ($slash is nonnull) $name = Str\slice($name, $slash + 1);
        return Str\trim_right($directory, '/\\').'/'.$name;
    }

    // Symfony's message for an upload that failed with the given error.
    public static function uploadErrorMessage(
        int $error,
        string $name,
    ): string {
        switch ($error) {
            case \UPLOAD_ERR_INI_SIZE:
                return Str\format(
                    'The file "%s" exceeds your upload_max_filesize ini directive (limit is %d KiB).',
                    $name,
                    (int)(self::maxFilesize() / 1024),
                );
            case \UPLOAD_ERR_FORM_SIZE:
                return Str\format(
                    'The file "%s" exceeds the upload limit defined in your form.',
                    $name,
                );
            case \UPLOAD_ERR_PARTIAL:
                return Str\format(
                    'The file "%s" was only partially uploaded.',
                    $name,
                );
            case \UPLOAD_ERR_NO_FILE:
                return 'No file was uploaded.';
            case \UPLOAD_ERR_CANT_WRITE:
                return Str\format(
                    'The file "%s" could not be written on disk.',
                    $name,
                );
            case \UPLOAD_ERR_NO_TMP_DIR:
                return
                    'File could not be uploaded: missing temporary directory.';
            case \UPLOAD_ERR_EXTENSION:
                return 'File upload was stopped by a PHP extension.';
            default:
                return Str\format(
                    'The file "%s" was not uploaded due to an unknown error.',
                    $name,
                );
        }
    }

    // The upload_max_filesize limit in bytes.
    private static function maxFilesize(): int {
        $size =
            Str\trim(Str\lowercase((string)\ini_get('upload_max_filesize')));
        if ($size === '') return \PHP_INT_MAX;
        $unit = $size[Str\length($size) - 1];
        $value = (int)$size;
        switch ($unit) {
            case 't':
                $value *= 1024;
                // FALLTHROUGH
            case 'g':
                $value *= 1024;
                // FALLTHROUGH
            case 'm':
                $value *= 1024;
                // FALLTHROUGH
            case 'k':
                $value *= 1024;
                break;
            default:
                break;
        }
        return $value;
    }
}
