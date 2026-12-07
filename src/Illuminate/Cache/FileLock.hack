namespace Illuminate\Cache;

final class FileLock extends CacheLock {
    public function __construct(
        private FileStore $files,
        string $name,
        int $seconds,
        ?string $owner = null,
    ) {
        parent::__construct($files, $name, $seconds, $owner);
    }

    <<__Override>>
    public async function acquire(): Awaitable<bool> {
        return await $this->files
            ->add($this->name, $this->owner, $this->seconds);
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */

    <<__Override>>
    public async function refresh(?int $seconds = null): Awaitable<bool> {
        return $this->files->refreshIfOwned(
            $this->name,
            $this->owner,
            $seconds ?? $this->seconds,
        );
    }
}
