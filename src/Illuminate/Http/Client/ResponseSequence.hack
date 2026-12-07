namespace Illuminate\Http\Client;

use namespace HH\Lib\C;

case type ResponseSequenceEntry = Response | HttpStubHandler;

final class ResponseSequence {
    private int $next = 0;
    private ?ResponseSequenceEntry $emptyResponse = null;

    public function __construct(
        private vec<ResponseSequenceEntry> $responses = vec[],
    ) {}

    public function push(
        FakeResponseBody $body = null,
        int $status = 200,
        FakeResponseHeaders $headers = dict[],
    ): this {
        return $this->pushResponse(Factory::response($body, $status, $headers));
    }

    public function pushStatus(
        int $status,
        FakeResponseHeaders $headers = dict[],
    ): this {
        return $this->push('', $status, $headers);
    }

    public function pushFile(
        string $filePath,
        int $status = 200,
        FakeResponseHeaders $headers = dict[],
    ): this {
        $contents = \file_get_contents($filePath);
        invariant($contents is string, 'Cannot read the response file');
        return $this->push($contents, $status, $headers);
    }

    public function pushFailedConnection(?string $message = null): this {
        return $this->pushResponse(Factory::failedConnection($message));
    }

    public function pushResponse(ResponseSequenceEntry $response): this {
        $this->responses[] = $response;
        return $this;
    }

    public function whenEmpty(ResponseSequenceEntry $response): this {
        $this->emptyResponse = $response;
        return $this;
    }

    public function dontFailWhenEmpty(): this {
        return $this->whenEmpty(Factory::response());
    }

    public function isEmpty(): bool {
        return $this->next >= C\count($this->responses);
    }

    public async function nextResponse(Request $request): Awaitable<?Response> {
        $response = $this->emptyResponse;
        if (!$this->isEmpty()) {
            $response = $this->responses[$this->next];
            $this->next++;
        }
        if ($response is null)
            throw new \OutOfBoundsException(
                'A request was made, but the response sequence is empty.',
            );
        if ($response is Response) return $response;
        return await $response($request);
    }
}
