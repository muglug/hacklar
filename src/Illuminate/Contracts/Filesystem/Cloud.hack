namespace Illuminate\Contracts\Filesystem;

// Laravel's Illuminate\Contracts\Filesystem\Cloud: a disk with public URLs.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface Cloud extends Filesystem {
    // Get the URL for the file at the given path.
    public function url(string $path): string;
}
