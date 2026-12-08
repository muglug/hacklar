namespace Illuminate\Foundation\Testing\Traits;

/**
 * Laravel's migrate:fresh options for the database testing traits.
 * The Seed, Seeder and WithoutMigrationEvents class attributes are read
 * from the test case or its parents, as in Laravel. Laravel also reads
 * optional $dropViews, $dropTypes, $seed and $seeder properties; here a
 * test case overrides the matching method instead. The options are
 * command-line tokens, as PendingCommand takes them.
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
        return $this->nearestTestCaseAttribute(
            \Illuminate\Foundation\Testing\Attributes\Seed::class,
        ) is nonnull;
    }

    // Whether migration events should be dispatched.
    protected function shouldDispatchMigrationEvents(): bool {
        return $this->nearestTestCaseAttribute(
            \Illuminate\Foundation\Testing\Attributes\WithoutMigrationEvents::class,
        ) is null;
    }

    // The seeder to run when refreshing the database, if any.
    protected function seeder(): ?string {
        return $this->nearestTestCaseAttribute(
            \Illuminate\Foundation\Testing\Attributes\Seeder::class,
        )
            ?->class;
    }

    // The attribute declared on the test case's class or a parent.
    private function nearestTestCaseAttribute<T as \HH\ClassAttribute>(
        class<T> $attribute,
    ): ?T {
        $class = new \ReflectionClass(static::class);
        while (true) {
            /* HAKANA_IGNORE[InvalidArgument] T is bounded by ClassAttribute; hh checks the call. */
            $found = $class->getAttributeClass($attribute);
            if ($found is nonnull) return $found;
            $parent = $class->getParentClass();
            if (!($parent is \ReflectionClass)) return null;
            $class = $parent;
        }
    }
}
