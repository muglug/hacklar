namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\IO;
use type Hacklar\JobQueue;
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;

/**
 * Shared setup for the queue command tests: job queues over one in-memory
 * SQLite database, whose queue.fails job always throws so that working it
 * records a failed job, and a console application run that returns the
 * exit code and all output.
 */
abstract final class QueueCommandFixture {
    public static async function database(): Awaitable<Connection> {
        $db = await \App\connect(null, ':memory:');
        await Migrator::run($db, \App\migrations($db->dialect()));
        return $db;
    }

    // A job queue for the named queue, with the always-failing job.
    public static function queue(
        Connection $db,
        string $queue = 'default',
    ): JobQueue {
        $jobs = new JobQueue($db, null, null, null, $queue);
        $jobs->register(
            'queue.fails',
            async $_ ==> {
                throw new \DomainException('queue command test');
            },
            vec[],
            shape('tries' => 1),
        );
        return $jobs;
    }

    // Pushes a failing job and works it, returning the failed job's ID.
    public static async function fail(JobQueue $jobs): Awaitable<string> {
        $id = await $jobs->push('queue.fails', 'payload');
        try {
            await $jobs->workOne();
        } catch (\DomainException $_) {
        }
        return $id;
    }

    // Runs the console arguments, returning the exit code and output.
    public static async function run(
        (function(Artisan): void) $register,
        vec<string> $arguments,
    ): Awaitable<(int, string)> {
        $artisan = new Artisan();
        $register($artisan);
        $output = new IO\MemoryHandle();
        $errors = new IO\MemoryHandle();
        $exitCode = await $artisan->run(
            $arguments,
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                $output,
                $errors,
                false,
            ),
        );
        return tuple($exitCode, $output->getBuffer().$errors->getBuffer());
    }
}
