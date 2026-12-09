namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HackCompat\View\ViewRegistry;
use type Illuminate\Http\{Request, StreamedEvent};
use type Illuminate\Routing\{Redirector, ResponseFactory};
use type Illuminate\Support\Facades\Exceptions;
use type Illuminate\View\Engines\EngineResolver;
use type Illuminate\View\Factory;

/**
 * Port of laravel/framework tests/Integration/Http/EventStreamResponseTest.php.
 *
 * response() is a ResponseFactory, and the callbacks are generators.
 * Laravel's Log::expects('error') mocks are Exceptions::fake() with
 * assertReported(), as the exception reaches the log through the handler.
 */
final class EventStreamResponseTest extends ApplicationTestCase {
    public async function testEventStreamResponse(): Awaitable<void> {
        $this->route(
            () ==> self::events(vec[
                new StreamedEvent('update', dict['message' => 'hello']),
                new StreamedEvent('update', dict['message' => 'world']),
            ]),
        );

        $response = await $this->get('/stream');

        $response->assertOk();
        $response->assertHeader(
            'Content-Type',
            'text/event-stream; charset=utf-8',
        );
        $response->assertHeader('X-Accel-Buffering', 'no');

        $content = $response->streamedContent();

        self::assertStringContainsString("event: update\n", $content);
        self::assertStringContainsString('data: {"message":"hello"}', $content);
        self::assertStringContainsString('data: {"message":"world"}', $content);
        self::assertStringContainsString('data: </stream>', $content);
    }

    public async function testEventStreamMessagesWithLineBreaksAreSentAsMultipleDataLines(
    ): Awaitable<void> {
        $this->route(
            () ==> self::events(vec[
                "Hello\nWorld",
                new StreamedEvent('chunk', "line 1\r\nline 2"),
            ]),
        );

        $content = (await $this->get('/stream'))->streamedContent();

        self::assertStringContainsString(
            "event: update\ndata: Hello\ndata: World\n\n",
            $content,
        );
        self::assertStringContainsString(
            "event: chunk\ndata: line 1\ndata: line 2\n\n",
            $content,
        );
        self::assertStringContainsString(
            "event: update\ndata: </stream>\n\n",
            $content,
        );
    }

    public async function testEventStreamEndMessageWithLineBreaksIsSentAsMultipleDataLines(
    ): Awaitable<void> {
        $this->route(
            () ==> self::events(vec['hello']),
            new StreamedEvent('end', "done\nbye"),
        );

        $content = (await $this->get('/stream'))->streamedContent();

        self::assertStringEndsWith(
            "event: end\ndata: done\ndata: bye\n\n",
            $content,
        );
    }

    public async function testEventStreamMessageCannotStartAnotherEvent(
    ): Awaitable<void> {
        $this->route(
            () ==> self::events(vec["harmless\n\nevent: injected\ndata: evil"]),
            null,
        );

        $content = (await $this->get('/stream'))->streamedContent();

        self::assertSame(
            "event: update\ndata: harmless\ndata: \ndata: event: injected\ndata: data: evil\n\n",
            $content,
        );
    }

    public async function testEventStreamExceptionDoesNotLeakToClient(
    ): Awaitable<void> {
        Exceptions::fake();

        $this->route(
            () ==> self::events(
                vec[new StreamedEvent('update', dict['message' => 'hello'])],
                'Something went wrong during streaming',
            ),
        );

        $response = await $this->get('/stream');
        $content = $response->streamedContent();

        Exceptions::assertReported(
            (\Throwable $e) ==>
                $e->getMessage() === 'Something went wrong during streaming',
        );
        self::assertStringContainsString("event: update\n", $content);
        self::assertStringContainsString('data: {"message":"hello"}', $content);
        self::assertStringNotContainsString(
            'Something went wrong during streaming',
            $content,
        );
        self::assertStringNotContainsString("event: error\n", $content);
        self::assertStringNotContainsString('data: </stream>', $content);
    }

    public async function testEventStreamExceptionIsReportedToExceptionHandler(
    ): Awaitable<void> {
        Exceptions::fake();

        $this->route(() ==> self::events(vec[], 'Test exception reporting'));

        $response = await $this->get('/stream');
        $response->streamedContent();

        Exceptions::assertReported(
            (\Throwable $e) ==> $e->getMessage() === 'Test exception reporting',
        );
    }

    // The messages, then an exception with the given message.
    private static function events(
        vec<mixed> $messages,
        ?string $throw = null,
    ): \Generator<int, mixed, void> {
        foreach ($messages as $message)
            yield $message;
        if ($throw is nonnull) throw new \Exception($throw);
    }

    private function route(
        (function(): Traversable<mixed>) $callback,
        ?\Illuminate\Contracts\Routing\EventStreamEnd $endStreamWith =
            '</stream>',
    ): void {
        $this->app
            ->router()
            ->get(
                '/stream',
                async $_ ==> $this->response()
                    ->eventStream($callback, dict[], $endStreamWith),
            );
    }

    // The application registers no routing service provider, so the
    // factory is built here; eventStream() renders no views.
    private function response(): ResponseFactory {
        return new ResponseFactory(
            new Factory(new EngineResolver(), new ViewRegistry()),
            new Redirector(new Request('GET', '/')),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_http_event_stream_response_test(
): Awaitable<void> {
    await (new EventStreamResponseTest())->run();
}
