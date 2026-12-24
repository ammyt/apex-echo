import {LightningElement, api} from 'lwc';

const options = [
    {label:'User Mode', value:'UserMode'},
    {label:'System Mode with Sharing', value:'SystemModeWithSharing'},
    {label:'System Mode without Sharing', value:'SystemModeWithoutSharing'}
];

export default class EchoExecutionMode extends LightningElement {
    @api value;
    @api triggering = false;
    options = options;
    get selected() { return this.value || 'UserMode'; }
    get help() {
        if (this.selected === 'UserMode') {
            return this.triggering ? 'Checks object and field permissions on the triggering records.' :
                'Uses the running user’s object, field and record access.';
        }
        const shared = this.selected === 'SystemModeWithSharing';
        if (!shared && this.selected !== 'SystemModeWithoutSharing') return 'Select a valid execution context.';
        const effect = this.triggering ? 'Only changes the current trigger rows.' :
            (shared ? 'Respects record sharing.' : 'Bypasses record sharing.');
        const permission = shared ? 'Echo_System_With_Sharing' : 'Echo_System_Without_Sharing';
        return 'Bypasses object and field permissions. ' + effect + ' The running user needs ' + permission + '.';
    }
    choose(event) {
        this.dispatchEvent(new CustomEvent('selection', {detail:{value:event.detail.value}}));
    }
}
