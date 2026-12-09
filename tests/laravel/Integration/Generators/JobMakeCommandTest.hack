namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/JobMakeCommandTest.php.
 *
 * A queued job carries a JOB name and a generated codec trait
 * (bin/job-codecs) for JobQueue::manageTyped(), and uses
 * Illuminate\Bus\Queueable, since jobs are not serialized objects. A
 * --sync job is a plain class with an async handle(), as Hack has no
 * Dispatchable trait.
 */
final class JobMakeCommandTest extends TestCase {
    public async function testItCanGenerateJobFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:job', vec['FooCreated']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Jobs;',
                'use type Illuminate\Contracts\Queue\ShouldQueue;',
                'final class FooCreated implements ShouldQueue',
                'use \Illuminate\Bus\Queueable;',
                "const string JOB = 'app.jobs.foocreated';",
            ],
            'app/Jobs/FooCreated.hack',
        );
        $this->assertFilenameNotExists(
            'tests/Feature/Jobs/FooCreatedTest.hack',
        );
    }

    public async function testItCanGenerateSyncJobFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:job', vec['FooCreated', '--sync']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Jobs;',
                'final class FooCreated',
                'public async function handle(): Awaitable<void>',
            ],
            'app/Jobs/FooCreated.hack',
        );
        $this->assertFileNotContains(
            vec[
                'ShouldQueue',
                'Queueable',
            ],
            'app/Jobs/FooCreated.hack',
        );
    }

    public async function testItCanGenerateJobFileWithTest(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:job', vec['FooCreated', '--test']),
        );

        $this->assertFilenameExists('app/Jobs/FooCreated.hack');
        $this->assertFilenameExists('tests/Feature/Jobs/FooCreatedTest.hack');
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_job_make_command_test(
): Awaitable<void> {
    await (new JobMakeCommandTest())->run();
}
