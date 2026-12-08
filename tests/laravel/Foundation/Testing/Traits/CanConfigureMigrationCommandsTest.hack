namespace Hacklar\Test\Laravel\Foundation\Testing\Traits;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Testing\Traits\CanConfigureMigrationCommands;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/Traits/CanConfigureMigrationCommandsTest.php.
 *
 * migrateFreshUsing() returns command-line tokens, so the false options
 * are absent rather than mapped to false; the mock class reads its
 * $dropViews and $dropTypes properties through the method overrides, and
 * exposes the protected method rather than reflecting on it.
 */
final class CanConfigureMigrationCommandsTest extends TestCase {
    <<__LateInit>>
    private CanConfigureMigrationCommandsTestMockClass $traitObject;

    <<__Override>>
    protected function setUp(): void {
        $this->traitObject = new CanConfigureMigrationCommandsTestMockClass();
    }

    public function testMigrateFreshUsingDefault(): void {
        self::assertEquals(vec[], $this->traitObject->options());
    }

    public function testMigrateFreshUsingWithPropertySets(): void {
        $this->traitObject->dropViews = true;
        self::assertEquals(vec['--drop-views'], $this->traitObject->options());
        $this->traitObject->dropViews = false;
        $this->traitObject->dropTypes = true;
        self::assertEquals(vec['--drop-types'], $this->traitObject->options());
        $this->traitObject->dropViews = true;
        $this->traitObject->dropTypes = true;
        self::assertEquals(
            vec['--drop-views', '--drop-types'],
            $this->traitObject->options(),
        );
    }

    public function testMigrateFreshUsingWithSeeding(): void {
        $this->traitObject->seed = true;
        self::assertEquals(vec['--seed'], $this->traitObject->options());
        $this->traitObject->seeder = 'UsersSeeder';
        self::assertEquals(
            vec['--seeder=UsersSeeder'],
            $this->traitObject->options(),
        );
    }
}

final class CanConfigureMigrationCommandsTestMockClass {
    use CanConfigureMigrationCommands;

    public bool $dropViews = false;
    public bool $dropTypes = false;
    public bool $seed = false;
    public ?string $seeder = null;

    public function options(): vec<string> {
        return $this->migrateFreshUsing();
    }

    <<__Override>>
    protected function shouldDropViews(): bool {
        return $this->dropViews;
    }

    <<__Override>>
    protected function shouldDropTypes(): bool {
        return $this->dropTypes;
    }

    <<__Override>>
    protected function shouldSeed(): bool {
        return $this->seed;
    }

    <<__Override>>
    protected function seeder(): ?string {
        return $this->seeder;
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_can_configure_migration_commands_test(
): Awaitable<void> {
    await (new CanConfigureMigrationCommandsTest())->run();
}
