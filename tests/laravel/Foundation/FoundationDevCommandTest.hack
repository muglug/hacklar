namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\{DevCommand, DevCommandColor};

/**
 * Port of laravel/framework tests/Foundation/FoundationDevCommandTest.php.
 *
 * The source is a dict (Laravel's array), and toArray() returns the
 * DevCommandArray shape. DevCommandColor is a string enum, so a color is
 * compared with the enum value itself (Laravel's ->value).
 */
final class FoundationDevCommandTest extends TestCase {
    public function testNameDefaultsToFirstWordOfCommand(): void {
        $command = new DevCommand('php artisan serve', dict[]);

        self::assertSame('php', $command->name());
    }

    public function testNameCanBeExplicitlySet(): void {
        $command = new DevCommand('php artisan serve', dict[], 'server');

        self::assertSame('server', $command->name());
    }

    public function testToArrayReturnsCommandDetails(): void {
        $command = new DevCommand('php artisan serve', dict[], 'server');

        self::assertSame(
            shape(
                'command' => 'php artisan serve',
                'name' => 'server',
                'color' => null,
                'source' => dict[],
                'priority' => DevCommand::PRIORITY_USERLAND,
            ),
            $command->toArray(),
        );
    }

    public function testColorCanBeSet(): void {
        $command = new DevCommand('php artisan serve', dict[], 'server');
        $result = $command->color('#ff0000');

        self::assertSame($command, $result);
        self::assertSame('#ff0000', $command->toArray()['color']);
    }

    public function testBlueColor(): void {
        $command = new DevCommand('cmd', dict[], 'test');
        $result = $command->blue();

        self::assertSame($command, $result);
        self::assertSame(DevCommandColor::BLUE, $command->toArray()['color']);
    }

    public function testPurpleColor(): void {
        $command = new DevCommand('cmd', dict[], 'test');
        $command->purple();

        self::assertSame(DevCommandColor::PURPLE, $command->toArray()['color']);
    }

    public function testPinkColor(): void {
        $command = new DevCommand('cmd', dict[], 'test');
        $command->pink();

        self::assertSame(DevCommandColor::PINK, $command->toArray()['color']);
    }

    public function testOrangeColor(): void {
        $command = new DevCommand('cmd', dict[], 'test');
        $command->orange();

        self::assertSame(DevCommandColor::ORANGE, $command->toArray()['color']);
    }

    public function testGreenColor(): void {
        $command = new DevCommand('cmd', dict[], 'test');
        $command->green();

        self::assertSame(DevCommandColor::GREEN, $command->toArray()['color']);
    }

    public function testYellowColor(): void {
        $command = new DevCommand('cmd', dict[], 'test');
        $command->yellow();

        self::assertSame(DevCommandColor::YELLOW, $command->toArray()['color']);
    }

    public function testColorMethodsAreFluent(): void {
        $command = new DevCommand('cmd', dict[], 'test');

        self::assertSame($command, $command->blue());
        self::assertSame($command, $command->purple());
        self::assertSame($command, $command->pink());
        self::assertSame($command, $command->orange());
        self::assertSame($command, $command->green());
        self::assertSame($command, $command->yellow());
    }
}

<<__EntryPoint>>
async function laravel_foundation_dev_command_test(): Awaitable<void> {
    await (new FoundationDevCommandTest())->run();
}
