namespace Illuminate\Contracts\Mail;

/* HAKANA_IGNORE[UnusedInterface] Laravel's contract, for application classes. */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Attachable {
    // Get an attachment instance for this entity.
    public function toMailAttachment(): \Illuminate\Mail\Attachment;
}
