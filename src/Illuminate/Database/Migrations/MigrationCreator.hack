namespace Illuminate\Database\Migrations;

use namespace HH\Lib\{C, Str};
use type Illuminate\Filesystem\Filesystem;

// A hook after a migration file is written, with its table and path.
type MigrationPostCreateHook = (function(?string, string): mixed);

/**
 * Laravel's migration file generator for this project's manifest
 * migrations. A migration is a pair of functions, m_<id>() for up and
 * m_<id>_down() for down, returning the statements for a dialect; the
 * create and update stubs build them with a Blueprint. IDs are a
 * YmdHis date prefix and the snake_case name (Laravel's Y_m_d_His prefix
 * would not form a valid manifest ID). Laravel checks that no class of the
 * migration's name exists; here no migration file in the directory may
 * carry the same name. The manifest is generated code, so register an
 * afterCreate() hook to refresh it (bin/migration --refresh).
 */
final class MigrationCreator {
    protected vec<MigrationPostCreateHook> $postCreate = vec[];
    protected ?string $currentMigrationPath = null;

    public function __construct(
        protected Filesystem $files,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?string $customStubPath = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected string $namespace = 'App\\Migrations',
    ) {}

    // Writes a new migration file in $path and returns its path.
    public function create(
        string $name,
        string $path,
        ?string $table = null,
        bool $create = false,
    ): string {
        $this->ensureMigrationDoesntAlreadyExist($name, $path);
        $stub = $this->getStub($table, $create);
        $path = $this->getCollisionFreePath($name, $path);
        $this->files->ensureDirectoryExists(\dirname($path));
        $this->files->put(
            $path,
            $this->populateStub($stub, $table, \basename($path, '.hack')),
        );
        $this->firePostCreateHooks($table, $path);
        return $path;
    }

    protected function ensureMigrationDoesntAlreadyExist(
        string $name,
        ?string $migrationPath = null,
    ): void {
        if ($migrationPath is null || $migrationPath === '') return;
        foreach (
            $this->files->glob($migrationPath.'/*.hack') ?? vec[] as $file
        ) {
            $id = \basename($file, '.hack');
            if (
                Str\ends_with($id, '_'.$name) &&
                \preg_match('/^[0-9]+$/', Str\strip_suffix($id, '_'.$name)) ===
                    1
            )
                throw new \InvalidArgumentException(
                    'A '.
                    $this->getClassName($name).
                    ' migration already exists.',
                );
        }
    }

    protected function getStub(?string $table, bool $create): string {
        $file = $table is null
            ? 'migration.stub'
            : ($create ? 'migration.create.stub' : 'migration.update.stub');
        $custom = $this->customStubPath;
        if ($custom is nonnull && $this->files->exists($custom.'/'.$file))
            return $this->files->get($custom.'/'.$file);
        return $this->files->get($this->stubPath().'/'.$file);
    }

    protected function populateStub(
        string $stub,
        ?string $table,
        string $id = '',
    ): string {
        if ($table is nonnull)
            $stub = Str\replace_every(
                $stub,
                dict[
                    'DummyTable' => $table,
                    '{{ table }}' => $table,
                    '{{table}}' => $table,
                ],
            );
        return Str\replace_every(
            $stub,
            dict['{{ namespace }}' => $this->namespace, '{{ id }}' => $id],
        );
    }

    protected function getClassName(string $name): string {
        return \Illuminate\Support\Str::studly($name);
    }

    protected function getPath(string $name, string $path): string {
        return $path.'/'.$this->getDatePrefix().'_'.$name.'.hack';
    }

    protected function getCollisionFreePath(
        string $name,
        string $path,
    ): string {
        $this->currentMigrationPath = $path;
        try {
            return $this->getPath($name, $path);
        } finally {
            $this->currentMigrationPath = null;
        }
    }

    protected function firePostCreateHooks(?string $table, string $path): void {
        foreach ($this->postCreate as $callback)
            $callback($table, $path);
    }

    public function afterCreate(MigrationPostCreateHook $callback): void {
        $this->postCreate[] = $callback;
    }

    // The current time as YmdHis, a second later for each migration in the
    // directory that already has the prefix.
    protected function getDatePrefix(): string {
        $time = \time();
        $path = $this->currentMigrationPath;
        if ($path is null) return self::stamp($time);
        while (
            !C\is_empty(
                $this->files->glob($path.'/'.self::stamp($time).'_*.hack') ??
                    vec[],
            )
        )
            $time++;
        return self::stamp($time);
    }

    private static function stamp(int $time): string {
        return (string)\date('YmdHis', $time);
    }

    public function stubPath(): string {
        return __DIR__.'/stubs';
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getFilesystem(): Filesystem {
        return $this->files;
    }
}
