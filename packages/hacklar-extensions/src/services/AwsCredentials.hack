namespace Hacklar;

use namespace HH\Lib\{C, File, Regex, Str};
type AwsCredentials = shape(
    'access_key' => string,
    'secret' => string,
    'token' => string,
    ?'expires' => int,
);
