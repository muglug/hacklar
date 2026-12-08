namespace Hacklar;

use namespace HH\Lib\IO;

abstract final class HttpStreams {
    public static async function open(
        \Hacklar\HttpClient $client,
        string $method,
        string $url,
        dict<string, string> $headers,
        ?string $body,
    ): Awaitable<\Hacklar\StreamResponse> {
        if ($client is \Hacklar\StreamingHttpClient)
            return await $client->open($method, $url, $headers, $body);
        $reply = await $client->request($method, $url, $headers, $body);
        return shape(
            'status' => $reply['status'],
            'headers' => $reply['headers'] ?? dict[],
            'body' => new IO\MemoryHandle($reply['body']),
        );
    }
}
