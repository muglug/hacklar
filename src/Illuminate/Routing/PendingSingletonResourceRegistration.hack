namespace Illuminate\Routing;

final class PendingSingletonResourceRegistration
    extends PendingResourceRegistration {
    public function creatable(): this {
        $this->options['creatable'] = true;
        return $this;
    }

    public function destroyable(): this {
        $this->options['destroyable'] = true;
        return $this;
    }
}
