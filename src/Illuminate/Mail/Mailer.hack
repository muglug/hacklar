namespace Illuminate\Mail;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type HackCompat\Mailer\Envelope;
use type HackCompat\Mailer\Transport\TransportInterface;
use type HackCompat\Mime\{DataPart, Email};
use type Illuminate\Contracts\Bus\QueueingDispatcher;
use type Illuminate\Contracts\Mail\{
    Mailable as MailableContract,
    MailableOrViews,
    MailQueue as MailQueueContract,
    Mailer as MailerContract,
    MailView,
    MailViews,
    MessageCallback,
};
use type Illuminate\Contracts\Queue\ShouldQueue;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Mail\Events\{MessageSending, MessageSent};

// The events a mailer dispatches.
case type MailEvent = MessageSending | MessageSent;

type GlobalAddress = shape('address' => string, 'name' => ?string);

/**
 * Laravel's mailer. There is no view factory: views are MailView callbacks
 * that render the body from the view data (see Contracts\Mail\Mailer), so
 * the constructor takes no view factory. Rendering and sending are
 * asynchronous. The queue is the bus dispatcher, which pushes the queued
 * mailable job to its connection and queue. Macros are not ported.
 */
final class Mailer implements MailerContract, MailQueueContract {
    // The global from address and name.
    protected ?GlobalAddress $from = null;

    // The global reply-to address and name.
    protected ?GlobalAddress $replyTo = null;

    // The global return path address.
    protected ?string $returnPath = null;

    // The global to address and name.
    protected ?GlobalAddress $to = null;

    // The queue dispatcher implementation.
    protected ?QueueingDispatcher $queue = null;

    // Create a new Mailer instance.
    public function __construct(
        protected string $name,
        protected TransportInterface $transport,
        protected ?Dispatcher<MailEvent> $events = null,
    ) {}

    // Set the global from address and name.
    public function alwaysFrom(string $address, ?string $name = null): void {
        $this->from = shape('address' => $address, 'name' => $name);
    }

    // Set the global reply-to address and name.
    public function alwaysReplyTo(string $address, ?string $name = null): void {
        $this->replyTo = shape('address' => $address, 'name' => $name);
    }

    // Set the global return path address.
    public function alwaysReturnPath(string $address): void {
        $this->returnPath = $address;
    }

    // Set the global to address and name.
    public function alwaysTo(string $address, ?string $name = null): void {
        $this->to = shape('address' => $address, 'name' => $name);
    }

    // Begin the process of mailing a mailable class instance.
    public function to(
        MailAddresses $users,
        ?string $name = null,
    ): PendingMail {
        if ($name is nonnull && $users is string)
            $users = new Mailables\Address($users, $name);
        return (new PendingMail($this))->to($users);
    }

    // Begin the process of mailing a mailable class instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function cc(
        MailAddresses $users,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $name = null,
    ): PendingMail {
        if ($name is nonnull && $users is string)
            $users = new Mailables\Address($users, $name);
        return (new PendingMail($this))->cc($users);
    }

    // Begin the process of mailing a mailable class instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function bcc(
        MailAddresses $users,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $name = null,
    ): PendingMail {
        if ($name is nonnull && $users is string)
            $users = new Mailables\Address($users, $name);
        return (new PendingMail($this))->bcc($users);
    }

    // Send a new message with only an HTML part.
    public function html(
        string $html,
        MessageCallback $callback,
    ): Awaitable<?SentMessage> {
        return
            $this->send(shape('html' => async $_ ==> $html), dict[], $callback);
    }

    // Send a new message with only a raw text part.
    public function raw(
        string $text,
        MessageCallback $callback,
    ): Awaitable<?SentMessage> {
        return $this->send(shape('raw' => $text), dict[], $callback);
    }

    // Send a new message with only a plain part.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function plain(
        MailView $view,
        dict<string, mixed> $data,
        MessageCallback $callback,
    ): Awaitable<?SentMessage> {
        return $this->send(shape('text' => $view), $data, $callback);
    }

    // Render the given message as a view.
    public async function render(
        MailViews $view,
        dict<string, mixed> $data = dict[],
    ): Awaitable<string> {
        list($html, $plain, $_) = $this->parseView($view);
        $message = $this->createMessage();
        $data['message'] = $message;
        $chosen = $html ?? $plain;
        $rendered = '';
        if ($chosen is nonnull)
            $rendered = await $this->renderView($chosen, $data);
        return $this->replaceEmbeddedAttachments(
            $rendered,
            $message->getSymfonyMessage()->getAttachments(),
        );
    }

    // Replace the embedded image attachments with raw, inline image data
    // for browser rendering.
    protected function replaceEmbeddedAttachments(
        string $renderedView,
        vec<DataPart> $attachments,
    ): string {
        $matches = Regex\every_match(
            $renderedView,
            re'/<img.+?src=[\'"]cid:([^\'"]+)[\'"].*?>/is',
        );
        foreach (Vec\unique(Vec\map($matches, $m ==> $m[1])) as $image) {
            foreach ($attachments as $attachment) {
                if (
                    (
                        $attachment->hasContentId() &&
                        $attachment->getContentId() === $image
                    ) ||
                    $attachment->getFilename() === $image
                ) {
                    $renderedView = Str\replace(
                        $renderedView,
                        'cid:'.$image,
                        'data:'.
                        $attachment->getContentType().
                        ';base64,'.
                        $attachment->bodyToString(),
                    );
                    break;
                }
            }
        }
        return $renderedView;
    }

    // Send a new message using a view.
    public async function send(
        MailableOrViews $view,
        dict<string, mixed> $data = dict[],
        ?MessageCallback $callback = null,
    ): Awaitable<?SentMessage> {
        if ($view is MailableContract) return await $this->sendMailable($view);
        $data['mailer'] = $this->name;
        // Once we have retrieved the view content for the e-mail we will set
        // the body of this message using the HTML type, which will provide a
        // simple wrapper to creating view based emails that are able to
        // receive arrays of data.
        list($html, $plain, $raw) = $this->parseView($view);
        $message = $this->createMessage();
        $data['message'] = $message;
        await $this->addContent($message, $html, $plain, $raw, $data);
        if ($callback is nonnull) $callback($message);
        // If a global "to" address has been set, we will set that address on
        // the mail message. This is primarily useful during local development
        // in which each message should be delivered into a single mail
        // address for inspection.
        if ($this->to is nonnull) $this->setGlobalToAndRemoveCcAndBcc($message);
        // Next we will determine if the message should be sent. We give the
        // developer one final chance to stop this message and then we will
        // send it to all of its recipients. We will then fire the sent event
        // for the sent message.
        $symfonyMessage = $message->getSymfonyMessage();
        if (await $this->shouldSendMessage($symfonyMessage, $data)) {
            $symfonySentMessage =
                await $this->sendSymfonyMessage($symfonyMessage);
            if ($symfonySentMessage is nonnull) {
                $sentMessage = new SentMessage($symfonySentMessage);
                await $this->dispatchSentEvent($sentMessage, $data);
                return $sentMessage;
            }
        }
        return null;
    }

    // Send the given mailable, or queue it when it should be queued.
    protected async function sendMailable(
        MailableContract $mailable,
    ): Awaitable<?SentMessage> {
        if ($mailable is ShouldQueue) {
            await $mailable->mailer($this->name)
                ->queue($this->requireQueue());
            return null;
        }
        return await $mailable->mailer($this->name)->send($this);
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
            return await $mailable->mailer($this->name)->send($this);
        return await $this->send($mailable, $data, $callback);
    }

    // Parse the given view into its HTML, plain and raw parts.
    protected function parseView(
        MailViews $view,
    ): (?MailView, ?MailView, ?string) {
        return tuple(
            $view['html'] ?? null,
            $view['text'] ?? null,
            $view['raw'] ?? null,
        );
    }

    // Add the content to a given message.
    protected async function addContent(
        Message $message,
        ?MailView $view,
        ?MailView $plain,
        ?string $raw,
        dict<string, mixed> $data,
    ): Awaitable<void> {
        if ($view is nonnull) {
            $html = await $this->renderView($view, $data);
            $message->html($html === '' ? ' ' : $html);
        }
        if ($plain is nonnull) {
            $text = await $this->renderView($plain, $data);
            $message->text($text === '' ? ' ' : $text);
        }
        if ($raw is nonnull) $message->text($raw);
    }

    // Render the given view.
    protected function renderView(
        MailView $view,
        dict<string, mixed> $data,
    ): Awaitable<string> {
        return $view($data);
    }

    // Set the global "to" address on the given message.
    protected function setGlobalToAndRemoveCcAndBcc(Message $message): void {
        $to = $this->to as nonnull;
        $message->forgetTo();
        $message->to($to['address'], $to['name'], true);
        $message->forgetCc();
        $message->forgetBcc();
    }

    // Queue a new mail message for sending.
    public function queue(
        MailableContract $view,
        ?string $queue = null,
    ): Awaitable<?string> {
        if ($queue is nonnull && $view is Mailable) $view->onQueue($queue);
        return $this->queueMailable($view);
    }

    private async function queueMailable(
        MailableContract $view,
    ): Awaitable<?string> {
        return await $view->mailer($this->name)->queue($this->requireQueue());
    }

    // Queue a new mail message for sending on the given queue.
    public function onQueue(
        string $queue,
        MailableContract $view,
    ): Awaitable<?string> {
        return $this->queue($view, $queue);
    }

    // Queue a new mail message for sending on the given queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function queueOn(
        string $queue,
        MailableContract $view,
    ): Awaitable<?string> {
        return $this->onQueue($queue, $view);
    }

    // Queue a new mail message for sending after $delay seconds.
    public async function later(
        int $delay,
        MailableContract $view,
        ?string $queue = null,
    ): Awaitable<?string> {
        if ($queue is nonnull && $view is Mailable) $view->onQueue($queue);
        return await $view->mailer($this->name)
            ->later($delay, $this->requireQueue());
    }

    // Queue a new mail message for sending after $delay seconds on the
    // given queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function laterOn(
        string $queue,
        int $delay,
        MailableContract $view,
    ): Awaitable<?string> {
        return $this->later($delay, $view, $queue);
    }

    private function requireQueue(): QueueingDispatcher {
        $queue = $this->queue;
        if ($queue is null) {
            throw new \InvalidArgumentException(
                'A queue dispatcher is required to queue mail.',
            );
        }
        return $queue;
    }

    // Create a new message instance.
    protected function createMessage(): Message {
        $message = new Message(new Email());
        // If a global from address has been specified we will set it on
        // every message instance so the developer does not have to repeat
        // themselves every time they create a new message.
        $from = $this->from;
        if ($from is nonnull && $from['address'] !== '')
            $message->from($from['address'], $from['name']);
        // When a global reply address was specified we will set this on
        // every message instance so the developer does not have to repeat
        // themselves every time they create a new message.
        $replyTo = $this->replyTo;
        if ($replyTo is nonnull && $replyTo['address'] !== '')
            $message->replyTo($replyTo['address'], $replyTo['name']);
        $returnPath = $this->returnPath;
        if ($returnPath is nonnull && $returnPath !== '')
            $message->returnPath($returnPath);
        return $message;
    }

    // Send a Symfony Email instance.
    protected function sendSymfonyMessage(
        Email $message,
    ): Awaitable<?\HackCompat\Mailer\SentMessage> {
        return $this->transport->send($message, Envelope::create($message));
    }

    // Determines if the email can be sent.
    protected async function shouldSendMessage(
        Email $message,
        dict<string, mixed> $data = dict[],
    ): Awaitable<bool> {
        $events = $this->events;
        if ($events is null) return true;
        return (await $events->until(new MessageSending($message, $data))) !==
            false;
    }

    // Dispatch the message sent event.
    protected async function dispatchSentEvent(
        SentMessage $message,
        dict<string, mixed> $data = dict[],
    ): Awaitable<void> {
        $events = $this->events;
        if ($events is nonnull)
            await $events->dispatch(new MessageSent($message, $data));
    }

    // Get the Symfony Transport instance.
    public function getSymfonyTransport(): TransportInterface {
        return $this->transport;
    }

    // Set the Symfony Transport instance.
    public function setSymfonyTransport(TransportInterface $transport): void {
        $this->transport = $transport;
    }

    // Set the queue dispatcher instance.
    public function setQueue(QueueingDispatcher $queue): this {
        $this->queue = $queue;
        return $this;
    }
}
