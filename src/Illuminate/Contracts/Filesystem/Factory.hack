namespace Illuminate\Contracts\Filesystem;

// Laravel's Illuminate\Contracts\Filesystem\Factory.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface Factory {
    // Get a filesystem implementation.
    public function disk(?string $name = null): Filesystem;
}
