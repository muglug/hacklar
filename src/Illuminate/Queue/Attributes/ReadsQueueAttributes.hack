namespace Illuminate\Queue\Attributes;

/**
 * Reads Laravel's queue attributes from a job class. Hack jobs are named
 * handlers, so the attributes go on a class that stands for the job (its
 * handler or input class), and queueAttributeOptions() turns them into the
 * Hacklar\JobOptions a job is registered with:
 *
 *   <<Tries(5), Backoff(10, 30), Timeout(20)>>
 *   final class SendInvoice { ... }
 *   $jobs->manageTyped($job, $handler, $_ ==>
 *       JobQueue::queueAttributeOptions(SendInvoice::class));
 *
 * Attributes are read with ReflectionClass::getAttributeClass when the job
 * is registered, as Model reads ObservedBy, not on each delivery: the
 * no-magic rule allows reading declared attributes once at registration,
 * and codegen would add a generated file per job class for no gain. The
 * class's parents are searched, as Laravel does; traits are not, since
 * Hack attributes on traits do not apply to the using class. Laravel also
 * lets a job's property override its attribute; Hack jobs have no job
 * object, so the attribute is the only source.
 */
trait ReadsQueueAttributes {
    // The attribute of the given class declared on $target or a parent.
    // Laravel falls back to the job object's property; a Hack job has no
    // job object, so the attribute is the only source.
    protected static function getAttributeValue<T as \HH\ClassLikeAttribute>(
        class<mixed> $target,
        class<T> $attributeClass,
    ): ?T {
        /* HAKANA_IGNORE[PossiblyInvalidArgument] T is bounded by ClassLikeAttribute; hh checks the call. */
        return static::getAttributeInstance($target, $attributeClass);
    }

    // Extract the value from an attribute instance: its first property, or
    // true for an attribute without properties.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function extractAttributeValue(
        \HH\ClassLikeAttribute $instance,
    ): mixed {
        $properties = \get_object_vars($instance);
        return \HH\Lib\C\is_empty($properties)
            ? true
            : \HH\Lib\C\first($properties);
    }

    // Get an instance of the given attribute class from the target class or
    // its parents.
    protected static function getAttributeInstance<T as \HH\ClassLikeAttribute>(
        class<mixed> $target,
        class<T> $attributeClass,
    ): ?T {
        $reflection = new \ReflectionClass($target);
        while (true) {
            /* HAKANA_IGNORE[PossiblyInvalidArgument] T is bounded by ClassLikeAttribute; hh checks the call. */
            $attribute = $reflection->getAttributeClass($attributeClass);
            if ($attribute is nonnull) return $attribute;
            $parent = $reflection->getParentClass();
            if ($parent is \ReflectionClass) {
                $reflection = $parent;
                continue;
            }
            return null;
        }
    }

    // Determine if a property declared on a child class overrides an
    // inherited attribute. A Hack job is a registered name with no job
    // object, so no property can.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function propertyOverridesAttribute(
        class<mixed> $_target,
        ?string $_property,
        class<mixed> $_attributeDeclaringClass,
    ): bool {
        return false;
    }

    // The job options a job class's queue attributes declare.
    public static function queueAttributeOptions(
        class<mixed> $job,
    ): \Hacklar\JobOptions {
        $options = shape();
        $tries = static::getAttributeValue($job, Tries::class);
        if ($tries is nonnull) $options['tries'] = $tries->tries;
        $backoff = static::getAttributeValue($job, Backoff::class);
        if ($backoff is nonnull) $options['backoff'] = $backoff->backoff;
        $timeout = static::getAttributeValue($job, Timeout::class);
        if ($timeout is nonnull)
            $options['timeout_ms'] = $timeout->timeout * 1000;
        $retryFor = static::getAttributeValue($job, RetryFor::class);
        if ($retryFor is nonnull) $options['retry_for'] = $retryFor->retryFor;
        $maxExceptions = static::getAttributeValue($job, MaxExceptions::class);
        if ($maxExceptions is nonnull)
            $options['max_errors'] = $maxExceptions->maxExceptions;
        if (
            static::getAttributeValue($job, DeleteWhenMissingModels::class)
                is nonnull
        )
            $options['fail_when_missing_models'] = false;
        if (static::getAttributeValue($job, FailOnTimeout::class) is nonnull)
            $options['fail_on_timeout'] = true;
        $queue = static::getAttributeValue($job, Queue::class);
        if ($queue is nonnull) $options['queue'] = $queue->queue;
        return $options;
    }

    // The connection a job class's Connection attribute names.
    public static function queueAttributeConnection(
        class<mixed> $job,
    ): ?string {
        return static::getAttributeValue($job, Connection::class)?->connection;
    }

    // The delay, in seconds, a job class's Delay attribute declares.
    public static function queueAttributeDelay(class<mixed> $job): ?int {
        return static::getAttributeValue($job, Delay::class)?->delay;
    }

    // The unique lock duration a job class's UniqueFor attribute declares.
    public static function queueAttributeUniqueFor(class<mixed> $job): ?int {
        return static::getAttributeValue($job, UniqueFor::class)?->uniqueFor;
    }

    // The debounce window and longest wait a job class's DebounceFor declares.
    public static function queueAttributeDebounceFor(
        class<mixed> $job,
    ): ?(int, ?int) {
        $debounce = static::getAttributeValue($job, DebounceFor::class);
        return $debounce is null
            ? null
            : tuple($debounce->debounceFor, $debounce->maxWait);
    }
}
