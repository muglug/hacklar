namespace Hacklar\Test\Laravel\Queue;

use type Illuminate\Queue\NullQueue;
use type Illuminate\Queue\Attributes\{
    Backoff,
    Connection,
    DebounceFor,
    Delay,
    MaxExceptions,
    Queue,
    Timeout,
    Tries,
    UniqueFor,
};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueAttributesTest.php.
 *
 * Laravel's Queue and Connection attributes run enum_value over their
 * argument; Hack attribute arguments are typed, so an enum declared
 * `as string` is passed as its string value and unit enums, which Hack
 * does not have, are left out:
 * - test_queue_attribute_normalizes_unit_enum_to_string
 * - test_connection_attribute_normalizes_unit_enum_to_string
 *
 * Added: the attributes are read from a job class with the queue's
 * queueAttributeOptions() and its connection, delay, unique and debounce
 * readers, which stand in for Laravel's per-job attribute lookups.
 */
final class QueueAttributesTest extends TestCase {
    public function test_queue_attribute_normalizes_backed_enum_to_string(
    ): void {
        $attribute = new Queue(QueueAttributeBackedEnum::DEFAULT);
        self::assertSame('default', $attribute->queue);
    }

    public function test_queue_attribute_keeps_string_as_string(): void {
        $attribute = new Queue('high');
        self::assertSame('high', $attribute->queue);
    }

    public function test_connection_attribute_normalizes_backed_enum_to_string(
    ): void {
        $attribute = new Connection(ConnectionAttributeBackedEnum::REDIS);
        self::assertSame('redis', $attribute->connection);
    }

    public function test_connection_attribute_keeps_string_as_string(): void {
        $attribute = new Connection('redis');
        self::assertSame('redis', $attribute->connection);
    }

    public function test_attributes_are_read_into_job_options(): void {
        $options = NullQueue::queueAttributeOptions(AttributedQueueJob::class);
        self::assertSame(5, $options['tries'] ?? null);
        self::assertSame(vec[10, 30], $options['backoff'] ?? null);
        self::assertSame(20000, $options['timeout_ms'] ?? null);
        self::assertSame(2, $options['max_errors'] ?? null);
        self::assertSame('high', $options['queue'] ?? null);
        self::assertSame(
            'redis',
            NullQueue::queueAttributeConnection(AttributedQueueJob::class),
        );
        self::assertSame(
            15,
            NullQueue::queueAttributeDelay(AttributedQueueJob::class),
        );
        self::assertSame(
            60,
            NullQueue::queueAttributeUniqueFor(AttributedQueueJob::class),
        );
        self::assertSame(
            tuple(30, 120),
            NullQueue::queueAttributeDebounceFor(AttributedQueueJob::class),
        );
    }

    public function test_jobs_without_attributes_have_no_options(): void {
        self::assertSame(
            shape(),
            NullQueue::queueAttributeOptions(QueueAttributeBackedEnum::class),
        );
        self::assertNull(
            NullQueue::queueAttributeConnection(
                QueueAttributeBackedEnum::class,
            ),
        );
        self::assertNull(
            NullQueue::queueAttributeDebounceFor(
                QueueAttributeBackedEnum::class,
            ),
        );
    }
}

enum QueueAttributeBackedEnum: string as string {
    DEFAULT = 'default';
    HIGH = 'high';
}

enum ConnectionAttributeBackedEnum: string as string {
    REDIS = 'redis';
    SQS = 'sqs';
}

<<
    Tries(5),
    Backoff(10, 30),
    Timeout(20),
    MaxExceptions(2),
    Queue('high'),
    Connection('redis'),
    Delay(15),
    UniqueFor(60),
    DebounceFor(30, 120),
>>
final class AttributedQueueJob {}

<<__EntryPoint>>
async function laravel_queue_queue_attributes_test(): Awaitable<void> {
    await (new QueueAttributesTest())->run();
}
