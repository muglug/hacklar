namespace Hacklar;

interface DeadlineHttpClient extends \Hacklar\HttpClient {
    public function withDeadline(
        \Hacklar\HttpDeadline $deadline,
    ): \Hacklar\HttpClient;
}
