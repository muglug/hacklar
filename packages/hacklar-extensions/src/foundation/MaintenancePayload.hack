namespace Hacklar;

use namespace HH\Lib\Vec;
use type Illuminate\Contracts\Foundation\{
    MaintenanceModePayload,
    MaintenanceModePayloadFor,
};

abstract final class MaintenancePayload {
    public static function decode(mixed $payload): MaintenanceModePayload {
        if ($payload === vec[]) return shape();
        invariant(
            $payload is MaintenanceModePayloadFor<_>,
            'Invalid maintenance mode payload',
        );
        $hasExclusions = Shapes::keyExists($payload, 'except');
        $excluded = $payload['except'] ?? null;
        $payload['except'] = $excluded is null
            ? null
            : Vec\map($excluded, $path ==> $path as string);
        if (!$hasExclusions) Shapes::removeKey(inout $payload, 'except');
        return $payload;
    }
}
