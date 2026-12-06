namespace Lara;

abstract final class HttpResponses {
    public static function toShape(
        \Illuminate\Http\Client\Response $response,
    ): \Lara\ClientResponse {
        return shape(
            'status' => $response->status(),
            'body' => $response->body(),
            'headers' => $response->headers(),
        );
    }
}
