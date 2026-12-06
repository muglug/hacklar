namespace Hacklar;

use namespace HH\Lib\Str;
abstract final class LineSocket {
    public static function send(string $address, string $line): void {
        $error = 0;
        $message = '';
        $stream = \stream_socket_client(
            $address,
            inout $error,
            inout $message,
            2.0,
            \STREAM_CLIENT_CONNECT,
        );
        invariant(
            $stream is resource,
            'Cloud event socket unavailable (%d %s)',
            (int)$error,
            (string)$message,
        );
        try {
            \stream_set_timeout($stream, 2);
            $line .= "\n";
            while ($line !== '') {
                $n = \fwrite($stream, $line);
                invariant($n is int && $n > 0, 'Cloud event write failed');
                $line = Str\slice($line, $n);
            }
        } finally {
            \fclose($stream);
        }
    }
}
