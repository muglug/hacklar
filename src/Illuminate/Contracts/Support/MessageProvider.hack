namespace Illuminate\Contracts\Support;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for message providers. */
interface MessageProvider {
    public function getMessageBag(): MessageBag;
}
