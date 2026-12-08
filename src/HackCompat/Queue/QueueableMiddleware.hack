namespace HackCompat\Queue;

/**
 * A job middleware object that can travel in a queued payload. Laravel
 * serializes a job's through() middleware with the job object; Hack cannot
 * rebuild an object from its class name, so a middleware given to
 * through() describes itself with toQueuePayload() and is rebuilt on the
 * worker by the decoder QueuedMiddleware::register() holds for its class.
 * Middleware that is not queueable (it holds closures) is declared when
 * the job is registered instead.
 */
interface QueueableMiddleware extends JobMiddleware {
    // The middleware's settings, as JSON-encodable values.
    public function toQueuePayload(): dict<string, mixed>;
}
