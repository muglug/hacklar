namespace Hacklar;

abstract final class HttpResponses {
    public static function toShape(
        \Illuminate\Http\Client\Response $response,
    ): \Hacklar\ClientResponse {
        return shape(
            'status' => $response->status(),
            'body' => $response->body(),
            'headers' => $response->headers(),
        );
    }
}
