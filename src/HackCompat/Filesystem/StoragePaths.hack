namespace HackCompat\Filesystem;

// Laravel's array|string paths (or disk names) for the filesystem methods
// that take one or several.
case type StoragePaths = string | vec<string>;

// What put() writes: contents, or a File or uploaded file (putFile() also
// takes a local path).
case type FileSource = string
    | \Illuminate\Http\File
    | \Illuminate\Http\UploadedFile;

// Laravel's put() options: a visibility, or an options array.
case type StorageOptions = string | dict<string, mixed>;

// Laravel's temporaryUploadUrl() result.
type TemporaryUploadUrl = shape(
    'url' => string,
    'headers' => dict<string, mixed>,
);

// Laravel's copyToDisk() and moveToDisk() target: a disk or a disk name.
case type DiskReference = string | \Illuminate\Contracts\Filesystem\Filesystem;
