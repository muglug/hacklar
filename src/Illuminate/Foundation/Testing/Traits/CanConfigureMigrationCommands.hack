namespace Illuminate\Foundation\Testing\Traits;

/**
 * Laravel's migrate:fresh options for the database testing traits.
 * Laravel reads optional $dropViews, $dropTypes, $seed and $seeder
 * properties and the Seed, Seeder and WithoutMigrationEvents attributes
 * by reflection; here a test case overrides the matching method instead.
 * The options are command-line tokens, as PendingCommand takes them.
 */
trait CanConfigureMigrationCommands {
    // The parameters that should be used when running "migrate:fresh".
    protected function migrateFreshUsing(): vec<string> {
        $parameters = vec[];
        if ($this->shouldDropViews()) $parameters[] = '--drop-views';
        if ($this->shouldDropTypes()) $parameters[] = '--drop-types';
        $seeder = $this->seeder();
        if ($seeder is nonnull) $parameters[] = '--seeder='.$seeder;
        else if ($this->shouldSeed()) $parameters[] = '--seed';
        return $parameters;
    }

    // Whether views should be dropped when refreshing the database.
    protected function shouldDropViews(): bool {
        return false;
    }

    // Whether types should be dropped when refreshing the database.
    protected function shouldDropTypes(): bool {
        return false;
    }

    // Whether the test database should be seeded.
    protected function shouldSeed(): bool {
        return false;
    }

    // Whether migration events should be dispatched.
    protected function shouldDispatchMigrationEvents(): bool {
        return true;
    }

    // The seeder to run when refreshing the database, if any.
    protected function seeder(): ?string {
        return null;
    }
}
