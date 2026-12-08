namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Mail\{
    Factory,
    Mailable as MailableContract,
    MailableOrViews,
    Mailer,
    MailQueue,
    MessageCallback,
};
use type Illuminate\Contracts\Queue\ShouldQueue;
use type Illuminate\Mail\{
    Mailable,
    MailAddresses,
    MailManager,
    PendingMail,
    SentMessage,
};
use type Illuminate\Support\Collection;

// Filters the recorded mailables.
type MailFakeFilter = (function(Mailable): bool);

/**
 * What Laravel's assertions take after the mailable class: a filter
 * callback, a count (assertSent's times), or recipient addresses.
 */
case type MailFakeCallback = MailFakeFilter | int | string | vec<string>;

/**
 * Laravel's mail fake. Mailables are matched by class name, given as
 * classname<Mailable>; Laravel's form taking only a closure typed by its
 * first parameter needs reflection on the closure and is not ported.
 * Mailables queued through the fake are recorded as the objects passed
 * in. Laravel's fake forwards other calls to the manager through __call;
 * that is not ported. Failed assertions throw invariant violations.
 */
final class MailFake implements Factory, Mailer, MailQueue, Fake {
    // The mailer currently being used to send a message.
    protected ?string $currentMailer;

    // All of the mailables that have been sent.
    protected vec<Mailable> $mailables = vec[];

    // All of the mailables that have been queued.
    protected vec<Mailable> $queuedMailables = vec[];

    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's fake takes the manager. */
        ?MailManager $manager = null,
    ) {
        $this->currentMailer = $manager?->getDefaultDriver();
    }

    // Assert that a mailable was sent based on a truth-test callback, a
    // number of times, or to the given addresses.
    public function assertSent(
        classname<Mailable> $mailable,
        ?MailFakeCallback $callback = null,
    ): void {
        list($mailable, $callback) =
            $this->prepareMailableAndCallback($mailable, $callback);
        if ($callback is int) {
            $this->assertSentTimes($mailable, $callback);
            return;
        }
        $suggestion = C\is_empty($this->queuedMailables)
            ? ''
            : ' Did you mean to use assertQueued() instead?';
        if ($callback is string || $callback is vec<_>) {
            foreach (self::addresses($callback) as $address)
                invariant(
                    $this->sent($mailable, $mail ==> $mail->hasTo($address))
                        ->isNotEmpty(),
                    '%s',
                    'The expected ['.
                    $mailable.
                    '] mailable was not sent to address ['.
                    $address.
                    '].'.
                    $suggestion,
                );
            return;
        }
        invariant(
            $this->sent($mailable, $callback)->isNotEmpty(),
            '%s',
            'The expected ['.$mailable.'] mailable was not sent.'.$suggestion,
        );
    }

    // Assert that a mailable was sent a number of times.
    public function assertSentTimes(
        classname<Mailable> $mailable,
        int $times = 1,
    ): void {
        $count = $this->mailablesOf($mailable)->count();
        invariant(
            $times === $count,
            '%s',
            'The expected ['.
            $mailable.
            '] mailable was sent '.
            self::times($count).
            ' instead of '.
            self::times($times).
            '.',
        );
    }

    // Assert that a mailable was sent once.
    public function assertSentOnce(classname<Mailable> $mailable): void {
        $this->assertSentTimes($mailable, 1);
    }

    // Determine if a mailable was not sent or queued to be sent based on a
    // truth-test callback.
    public function assertNotOutgoing(
        classname<Mailable> $mailable,
        ?MailFakeCallback $callback = null,
    ): void {
        $this->assertNotSent($mailable, $callback);
        $this->assertNotQueued($mailable, $callback);
    }

    // Determine if a mailable was not sent based on a truth-test callback,
    // or to the given addresses.
    public function assertNotSent(
        classname<Mailable> $mailable,
        ?MailFakeCallback $callback = null,
    ): void {
        if ($callback is string || $callback is vec<_>) {
            foreach (self::addresses($callback) as $address)
                invariant(
                    $this->sent($mailable, $mail ==> $mail->hasTo($address))
                        ->isEmpty(),
                    '%s',
                    'The unexpected ['.
                    $mailable.
                    '] mailable was sent to address ['.
                    $address.
                    '].',
                );
            return;
        }
        invariant(
            $this->sent($mailable, $callback is int ? null : $callback)
                ->isEmpty(),
            '%s',
            'The unexpected ['.$mailable.'] mailable was sent.',
        );
    }

    // Assert that no mailables were sent or queued to be sent.
    public function assertNothingOutgoing(): void {
        $this->assertNothingSent();
        $this->assertNothingQueued();
    }

    // Assert that no mailables were sent.
    public function assertNothingSent(): void {
        invariant(
            C\is_empty($this->mailables),
            '%s',
            "The following mailables were sent unexpectedly:\n\n- ".
            self::names($this->mailables).
            "\n",
        );
    }

    // Assert if a mailable was queued based on a truth-test callback, a
    // number of times, or to the given addresses.
    public function assertQueued(
        classname<Mailable> $mailable,
        ?MailFakeCallback $callback = null,
    ): void {
        if ($callback is int) {
            $this->assertQueuedTimes($mailable, $callback);
            return;
        }
        if ($callback is string || $callback is vec<_>) {
            foreach (self::addresses($callback) as $address)
                invariant(
                    $this->queued($mailable, $mail ==> $mail->hasTo($address))
                        ->isNotEmpty(),
                    '%s',
                    'The expected ['.
                    $mailable.
                    '] mailable was not queued to address ['.
                    $address.
                    '].',
                );
            return;
        }
        invariant(
            $this->queued($mailable, $callback)->isNotEmpty(),
            '%s',
            'The expected ['.$mailable.'] mailable was not queued.',
        );
    }

    // Assert if a mailable was queued a number of times.
    public function assertQueuedTimes(
        classname<Mailable> $mailable,
        int $times = 1,
    ): void {
        $count = $this->queuedMailablesOf($mailable)->count();
        invariant(
            $times === $count,
            '%s',
            'The expected ['.
            $mailable.
            '] mailable was queued '.
            self::times($count).
            ' instead of '.
            self::times($times).
            '.',
        );
    }

    // Assert that a mailable was queued once.
    public function assertQueuedOnce(classname<Mailable> $mailable): void {
        $this->assertQueuedTimes($mailable, 1);
    }

    // Determine if a mailable was not queued based on a truth-test
    // callback, or to the given addresses.
    public function assertNotQueued(
        classname<Mailable> $mailable,
        ?MailFakeCallback $callback = null,
    ): void {
        if ($callback is string || $callback is vec<_>) {
            foreach (self::addresses($callback) as $address)
                invariant(
                    $this->queued($mailable, $mail ==> $mail->hasTo($address))
                        ->isEmpty(),
                    '%s',
                    'The unexpected ['.
                    $mailable.
                    '] mailable was queued to address ['.
                    $address.
                    '].',
                );
            return;
        }
        invariant(
            $this->queued($mailable, $callback is int ? null : $callback)
                ->isEmpty(),
            '%s',
            'The unexpected ['.$mailable.'] mailable was queued.',
        );
    }

    // Assert that no mailables were queued.
    public function assertNothingQueued(): void {
        invariant(
            C\is_empty($this->queuedMailables),
            '%s',
            "The following mailables were queued unexpectedly:\n\n- ".
            self::names($this->queuedMailables).
            "\n",
        );
    }

    // Assert the total number of mailables that were sent.
    public function assertSentCount(int $count): void {
        $total = C\count($this->mailables);
        invariant(
            $count === $total,
            'The total number of mailables sent was %d instead of %d.',
            $total,
            $count,
        );
    }

    // Assert the total number of mailables that were queued.
    public function assertQueuedCount(int $count): void {
        $total = C\count($this->queuedMailables);
        invariant(
            $count === $total,
            'The total number of mailables queued was %d instead of %d.',
            $total,
            $count,
        );
    }

    // Assert the total number of mailables that were sent or queued.
    public function assertOutgoingCount(int $count): void {
        $total = C\count($this->mailables) + C\count($this->queuedMailables);
        invariant(
            $count === $total,
            'The total number of outgoing mailables was %d instead of %d.',
            $total,
            $count,
        );
    }

    // Get all of the mailables matching a truth-test callback.
    public function sent(
        classname<Mailable> $mailable,
        ?MailFakeFilter $callback = null,
    ): Collection<int, Mailable> {
        return self::matching($this->mailables, $mailable, $callback);
    }

    // Determine if the given mailable has been sent.
    public function hasSent(classname<Mailable> $mailable): bool {
        return $this->sent($mailable)->isNotEmpty();
    }

    // Get all of the queued mailables matching a truth-test callback.
    public function queued(
        classname<Mailable> $mailable,
        ?MailFakeFilter $callback = null,
    ): Collection<int, Mailable> {
        return self::matching($this->queuedMailables, $mailable, $callback);
    }

    // Determine if the given mailable has been queued.
    public function hasQueued(classname<Mailable> $mailable): bool {
        return $this->queued($mailable)->isNotEmpty();
    }

    private static function matching(
        vec<Mailable> $mailables,
        classname<Mailable> $type,
        ?MailFakeFilter $callback,
    ): Collection<int, Mailable> {
        return new Collection(Vec\filter(
            $mailables,
            $mail ==>
                \is_a($mail, $type) && ($callback is null || $callback($mail)),
        ));
    }

    // Get all of the mailed mailables for a given type.
    protected function mailablesOf(
        classname<Mailable> $type,
    ): Collection<int, Mailable> {
        return self::matching($this->mailables, $type, null);
    }

    // Get all of the queued mailables for a given type.
    protected function queuedMailablesOf(
        classname<Mailable> $type,
    ): Collection<int, Mailable> {
        return self::matching($this->queuedMailables, $type, null);
    }

    /**
     * Laravel infers the mailable class from a closure's first parameter
     * when only a closure is given. Hack cannot reflect a closure's
     * parameter type, so the class is always passed; this pairs it with
     * the callback, as Laravel's helper returns them.
     */
    protected function prepareMailableAndCallback(
        classname<Mailable> $mailable,
        ?MailFakeCallback $callback,
    ): (classname<Mailable>, ?MailFakeCallback) {
        return tuple($mailable, $callback);
    }

    // Get a mailer instance by name.
    public function mailer(?string $name = null): this {
        $this->currentMailer = $name;
        return $this;
    }

    // Get a mailer driver instance.
    public function driver(?string $driver = null): this {
        return $this->mailer($driver);
    }

    // Begin the process of mailing a mailable class instance.
    public function to(MailAddresses $users): PendingMail {
        return (new PendingMailFake($this))->to($users);
    }

    // Begin the process of mailing a mailable class instance.
    public function cc(MailAddresses $users): PendingMail {
        return (new PendingMailFake($this))->cc($users);
    }

    // Begin the process of mailing a mailable class instance.
    public function bcc(MailAddresses $users): PendingMail {
        return (new PendingMailFake($this))->bcc($users);
    }

    // Send a new message with only a raw text part; the fake drops it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function raw(
        string $text,
        MessageCallback $callback,
    ): Awaitable<?SentMessage> {
        return null;
    }

    // Send a new message with only an HTML part; the fake drops it.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function html(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $html,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        MessageCallback $callback,
    ): Awaitable<?SentMessage> {
        return async {
            return null;
        };
    }

    // Send a new message with only a plain part; the fake drops it.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function plain(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Illuminate\Contracts\Mail\MailView $view,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        dict<string, mixed> $data,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        MessageCallback $callback,
    ): Awaitable<?SentMessage> {
        return async {
            return null;
        };
    }

    // Send a new message using a view.
    public async function send(
        MailableOrViews $view,
        dict<string, mixed> $data = dict[],
        ?MessageCallback $callback = null,
    ): Awaitable<?SentMessage> {
        if ($view is MailableContract)
            await $this->sendMail($view, $view is ShouldQueue);
        return null;
    }

    // Send a new message synchronously using a view.
    public async function sendNow(
        MailableOrViews $mailable,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?MessageCallback $callback = null,
    ): Awaitable<?SentMessage> {
        if ($mailable is MailableContract)
            await $this->sendMail($mailable, false);
        return null;
    }

    // Send a new message using a view.
    protected async function sendMail(
        MailableContract $view,
        bool $shouldQueue = false,
    ): Awaitable<void> {
        if (!($view is Mailable)) return;
        $view->mailer($this->currentMailer);
        if ($shouldQueue) {
            await $this->queue($view);
            return;
        }
        $this->currentMailer = null;
        $this->mailables[] = $view;
    }

    // Queue a new message for sending.
    public async function queue(
        MailableContract $view,
        ?string $queue = null,
    ): Awaitable<?string> {
        if (!($view is Mailable)) return null;
        if ($queue is nonnull) $view->onQueue($queue);
        $view->mailer($this->currentMailer);
        $this->currentMailer = null;
        $this->queuedMailables[] = $view;
        return null;
    }

    // Queue a new e-mail message for sending on the given queue.
    public function onQueue(
        string $queue,
        MailableContract $view,
    ): Awaitable<?string> {
        return $this->queue($view, $queue);
    }

    // Queue a new e-mail message for sending on the given queue.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function queueOn(
        string $queue,
        MailableContract $view,
    ): Awaitable<?string> {
        return $this->onQueue($queue, $view);
    }

    // Queue a new e-mail message for sending after (n) seconds.
    public function later(
        int $delay,
        MailableContract $view,
        ?string $queue = null,
    ): Awaitable<?string> {
        return $this->queue($view, $queue);
    }

    // Queue a new e-mail message for sending after (n) seconds on the
    // given queue.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function laterOn(
        string $queue,
        int $delay,
        MailableContract $view,
    ): Awaitable<?string> {
        return $this->later($delay, $view, $queue);
    }

    // Forget all of the resolved mailer instances.
    public function forgetMailers(): this {
        $this->currentMailer = null;
        return $this;
    }

    private static function addresses(MailFakeCallback $callback): vec<string> {
        if ($callback is string) return vec[$callback];
        return $callback is vec<_> ? $callback : vec[];
    }

    private static function times(int $count): string {
        return (string)$count.($count === 1 ? ' time' : ' times');
    }

    private static function names(vec<Mailable> $mailables): string {
        return
            Str\join(Vec\map($mailables, $mail ==> \get_class($mail)), "\n- ");
    }
}
