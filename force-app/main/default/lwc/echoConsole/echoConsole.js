import registryHealth from '@salesforce/apex/EchoAdmin.registryHealth';
import deployRegistry from '@salesforce/apex/EchoAdmin.deployRegistry';
import deployAccess from '@salesforce/customPermission/Deploy_Echo_Registry';
import { LightningElement } from 'lwc';
import listActions from '@salesforce/apex/EchoAdmin.listActions';
import validateDraft from '@salesforce/apex/EchoAdmin.validateDraft';
const options = text => text.split(' ').map(value => ({ label: value, value }));
const fields = 'ObjectName Operation Stage ActionType ExecutionOrder Active FlowName IncludePrior ApexClass Formula ErrorField ErrorMessage EntryCondition BypassPermission'.split(' ').map(s => s + '__c');
const escapeXml = value => String(value).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const phases = ['BEFORE', 'VALIDATION', 'AFTER'];
const eventNames = { INSERT:'Created', UPDATE:'Updated', DELETE:'Deleted', UNDELETE:'Restored' };
const kindNames = { APEX:'Apex', FLOW:'Flow', VALIDATION:'Formula' };
const stageNames = { BEFORE:'Before save', VALIDATION:'Validation rules', AFTER:'Actions and related records' };
const byOrder = (a,b) => a.ExecutionOrder__c - b.ExecutionOrder__c ||
    (a.DeveloperName < b.DeveloperName ? -1 : a.DeveloperName > b.DeveloperName ? 1 : 0);
const asOption = (value,label,selected) => ({value,label,selected:value===selected});
const toDraft = a => {
    const result = {DeveloperName:a.DeveloperName,MasterLabel:a.MasterLabel || a.Label || a.DeveloperName};
    fields.forEach(f => { result[f] = a[f] ?? null; });
    return result;
};
export default class EchoConsole extends LightningElement {
    ops = options('INSERT UPDATE DELETE UNDELETE');
    stages = options(phases.join(' '));
    kinds = options('APEX FLOW VALIDATION');
    items = [];
    query = '';
    kind = '';
    status = '';
    objectName = 'Account';
    operation = 'INSERT';
    collapsed = [];
    filtersOpen = false;
    helpOpen = false;
    draft;
    valid = false;
    existing = false;
    busy = false;
    loading = false;
    dirty = false;
    confirmClose = false;
    ordering = '';
    changes = {};
    error = '';
    message = '';
    canDeploy = !!deployAccess;
    reviewing = false;
    jobId = '';
    get submittedRows() {
        return this.ordering ? this.orderRows.filter(r=>Object.prototype.hasOwnProperty.call(this.changes,r.DeveloperName)).map(toDraft)
            : this.draft ? [toDraft(this.draft)] : [];
    }
    get showFooter() { return !this.confirmClose; }
    get editing() { return !!(this.draft || this.ordering); }
    get scopeLocked() { return this.loading || this.editing || this.busy; }
    get loadError() { return this.editing ? '' : this.error; }
    get workspaceClass() { return this.editing ? 'workspace split' : 'workspace'; }
    get subtitle() {
        if(this.ordering) return this.objectName+' · '+this.eventLabel;
        return [this.draft.ObjectName__c,eventNames[this.draft.Operation__c],kindNames[this.draft.ActionType__c]].join(' · ');
    }
    get reviewLabel() { return this.busy ? 'Validating…' : 'Review changes'; }
    get deployLabel() { return this.busy ? 'Submitting…' : 'Deploy to this org'; }
    get reviewRows() {
        return this.submittedRows.sort(byOrder).map(r=>({
            ...r,
            details:[r.ObjectName__c,r.Operation__c,r.Stage__c,'Order '+r.ExecutionOrder__c,r.Active__c?'Active':'Inactive'].join(' · '),
            target:r.FlowName__c || r.ApexClass__c || r.Formula__c
        }));
    }
    async review() {
        if(this.busy) return;
        if(this.ordering) await this.validateOrder();
        else await this.validate();
        if(!this.blocked) {
            this.reviewing=true;
            this.focusEditor();
        }
    }
    cancelDeploy() { this.reviewing=false; this.error=''; this.focusEditor(); }
    onKey(e) {
        if(e.key!=='Escape' || this.busy || e.defaultPrevented) return;
        if(this.confirmClose) this.keep();
        else if(this.reviewing) this.cancelDeploy();
        else this.back();
    }
    async submitDeploy() {
        if(this.blocked || !this.reviewing || !this.canDeploy) return;
        const rows=this.submittedRows;
        const originals=this.items.filter(a=>rows.some(r=>r.DeveloperName===a.DeveloperName)).map(toDraft);
        this.busy=true;
        this.error='';
        try {
            this.jobId=await deployRegistry({payload:JSON.stringify(rows),baselineJson:JSON.stringify(originals)});
            this.objectName=rows[0].ObjectName__c;
            this.operation=rows[0].Operation__c;
            this.clearFilters();
            this.closeEditor();
        } catch(e) { this.error=e.body?.message||e.message; }
        finally { this.busy=false; }
    }
    acknowledge() { this.jobId=''; this.load(); }
    healthOpen = false;
    checkingHealth = false;
    healthFindings = [];
    healthSummary = '';
    closeHealth() { this.healthOpen = false; }
    async runHealth() {
        if (this.checkingHealth) return;
        this.healthOpen = true;
        this.checkingHealth = true;
        this.healthFindings = [];
        this.healthSummary = 'Checking deployed registrations…';
        try {
            const report = JSON.parse(await registryHealth());
            const rank = ['Error','Warning','Review','Passed','Inactive'];
            this.healthFindings = report.findings.map((row,i) => ({
                ...row, key: row.name + ':' + i,
                name: row.active ? row.name : row.name + ' (inactive)'
            })).sort((a,b) => rank.indexOf(a.status)-rank.indexOf(b.status) || a.name.localeCompare(b.name));
            const review = report.findings.filter(row => row.status === 'Review').length;
            this.healthSummary = report.checked
                ? report.checked+' checked · '+report.errors.length+' errors · '+report.warnings.length+' warnings · '+review+' for review'
                : 'No registrations found. Create an action to get started.';
        } catch (e) {
            this.healthSummary = 'Health check failed. ' + (e.body?.message || e.message);
        } finally {
            this.checkingHealth = false;
        }
    }
    connectedCallback() { this.load(); }
    async load() {
        this.error = '';
        this.loading = true;
        try {
            const data = await listActions();
            this.items = [...data].sort(byOrder);
            if (!this.items.some(a=>a.ObjectName__c===this.objectName) && this.items.length) {
                this.objectName = this.items[0].ObjectName__c;
                this.operation = this.items[0].Operation__c;
            }
        } catch (e) { this.error = e.body?.message || e.message; }
        finally { this.loading = false; }
    }
    get objects() {
        return [...new Set([this.objectName,...this.items.map(x=>x.ObjectName__c)])].sort()
            .map(x=>asOption(x,x,this.objectName));
    }
    get article() { return /^[aeiou]/i.test(this.objectName) ? 'an' : 'a'; }
    get events() { return Object.keys(eventNames).map(k=>asOption(k,eventNames[k],this.operation)); }
    get eventLabel() { return eventNames[this.operation]; }
    get filterKinds() {
        return [asOption('','All types',this.kind),...Object.keys(kindNames).map(k=>asOption(k,kindNames[k],this.kind))];
    }
    get statuses() { return ['','Active','Inactive'].map(s=>asOption(s,s||'All statuses',this.status)); }
    get filtered() { return !!(this.query.trim() || this.status || this.kind); }
    get scoped() {
        return this.items.filter(a=>a.ObjectName__c===this.objectName && a.Operation__c===this.operation);
    }
    get visible() {
        const q = this.query.trim().toLowerCase();
        return this.scoped.filter(a=>(!this.kind || a.ActionType__c===this.kind)
            && (!this.status || a.Active__c===(this.status==='Active'))
            && [a.MasterLabel,a.Label,a.DeveloperName,a.ApexClass__c,a.FlowName__c,a.Stage__c,a.ActionType__c,
                a.Formula__c,a.EntryCondition__c].join(' ').toLowerCase().includes(q));
    }
    get summary() {
        const rows=this.visible;
        return (this.filtered ? rows.length+' of '+this.scoped.length : rows.length)
            + (this.scoped.length===1?' action':' actions')+' · '+rows.filter(a=>a.Active__c).length+' active · '+this.objectName+' / '+this.operation;
    }
    get applicable() { return this.operation==='UNDELETE' ? ['AFTER'] : phases; }
    stageTitle(k) {
        if(this.operation==='DELETE') {
            if(k==='BEFORE') return 'Before delete';
            if(k==='AFTER') return 'After delete';
        }
        if(this.operation==='UNDELETE') return 'After restore';
        return stageNames[k];
    }
    get groups() {
        const visible=this.visible;
        const scoped=this.scoped;
        return this.applicable.map((key,i)=>{
            const rows=visible.filter(a=>a.Stage__c===key).map(a=>({
                ...a,selected:this.existing && this.draft?.DeveloperName===a.DeveloperName?'true':'false',label:a.MasterLabel || a.Label || a.DeveloperName,
                target:a.ActionType__c==='FLOW'?a.FlowName__c:a.ActionType__c==='APEX'?a.ApexClass__c:a.ErrorMessage__c,
                state:a.Active__c?'Active':'Inactive',stateClass:a.Active__c?'state on':'state',
                kindClass:'kind '+a.ActionType__c.toLowerCase(),kindLabel:kindNames[a.ActionType__c]
            }));
            const total=scoped.filter(a=>a.Stage__c===key).length;
            return {key,rows,connector:i>0,title:(i+1)+'. '+this.stageTitle(key),expanded:!this.collapsed.includes(key),
                detail:rows.length+(rows.length===1?' action':' actions')+' · Sorted by execution order',
                noOrder:!total || this.busy,empty:!rows.length,emptyText:total?'No matching actions':'No actions registered',
                createLabel:key==='VALIDATION'?'New rule':'New action'};
        });
    }
    get collapseLabel() { return this.collapsed.length===this.applicable.length?'Expand all':'Collapse all'; }
    toggleAll() { this.collapsed=this.collapsed.length===this.applicable.length?[]:[...this.applicable]; }
    toggleStage(e) {
        const k=e.currentTarget.dataset.stage;
        this.collapsed=this.collapsed.includes(k)?this.collapsed.filter(x=>x!==k):[...this.collapsed,k];
    }
    toggleHelp() { this.helpOpen=!this.helpOpen; }
    toggleFilters() { this.filtersOpen=!this.filtersOpen; }
    changeObject(e) { this.objectName=e.target.value; this.collapsed=[]; this.clearFilters(); }
    changeOp(e) { this.operation=e.target.value; this.collapsed=[]; this.clearFilters(); }
    changeQuery(e) { this.query=e.target.value; }
    changeKind(e) { this.kind=e.target.value; }
    changeStatus(e) { this.status=e.target.value; }
    clearFilters() { this.query=''; this.status=''; this.kind=''; }
    get isFlow() { return this.draft?.ActionType__c === 'FLOW'; }
    get isValidation() { return this.draft?.ActionType__c === 'VALIDATION'; }
    get isApex() { return this.draft?.ActionType__c === 'APEX'; }
    get blocked() { return !this.valid || this.busy; }
    get editorTitle() {
        if(this.ordering) return 'Edit order · '+this.stageTitle(this.ordering);
        return this.existing ? this.draft.DeveloperName : 'New registration';
    }
    exported=new Set();
    pending;
    opener;
    reset() {
        this.pending=undefined;
        this.reviewing=false;
        this.exported.clear();
        this.valid=false;
        this.message='';
        this.error='';
        this.confirmClose=false;
    }
    focusEditor() { this.needsFocus=true; }
    renderedCallback() {
        if(this.needsFocus){
            this.needsFocus=false;
            const body=this.template.querySelector('.body');
            if(body) body.scrollTop=0;
            const target=this.template.querySelector(this.confirmClose?'.keep':'h2');
            if(target) target.focus({preventScroll:true});
            else if(this.opener?.isConnected) this.opener.focus({preventScroll:true});
            else this.template.querySelector('.scope select')?.focus();
        }
    }
    select(e) { this.open('select',e.currentTarget); }
    create(e) { this.open('create',e.currentTarget); }
    order(e) { this.open('order',e.currentTarget); }
    open(mode,button) {
        if(this.busy) return;
        const {stage,name}=button.dataset;
        if(mode==='select' && this.existing && this.draft?.DeveloperName===name) {
            this.template.querySelector('h2')?.focus();
            return;
        }
        if(this.dirty) {
            this.pending={mode,button};
            this.confirmClose=true;
            this.focusEditor();
            return;
        }
        this.closeEditor();
        this.opener=button;
        if(mode==='order') this.ordering=stage;
        else if(mode==='select') {
            this.existing=true;
            this.draft=toDraft(this.items.find(a=>a.DeveloperName===name));
        } else {
            const highest=this.scoped.filter(a=>a.Stage__c===stage).reduce((max,a)=>Math.max(max,a.ExecutionOrder__c),0);
            this.draft={ObjectName__c:this.objectName,Operation__c:this.operation,Stage__c:stage,
                ActionType__c:stage==='VALIDATION'?'VALIDATION':'APEX',
                ExecutionOrder__c:Math.min(999999,highest+10),Active__c:false,IncludePrior__c:false};
        }
    }
    back() {
        if(this.busy) return;
        this.pending=undefined;
        if(this.dirty) { this.confirmClose=true; this.focusEditor(); }
        else this.closeEditor();
    }
    keep() { this.pending=undefined; this.confirmClose=false; this.focusEditor(); }
    discard() {
        const next=this.pending;
        this.closeEditor();
        if(next) this.open(next.mode,next.button);
    }
    closeEditor() {
        this.reset(); this.draft=undefined; this.existing=false; this.ordering=''; this.changes={}; this.dirty=false;
        this.focusEditor();
    }
    get orderRows() {
        return this.scoped.filter(a=>a.Stage__c===this.ordering).map(a=>{
            const changed=Object.prototype.hasOwnProperty.call(this.changes,a.DeveloperName);
            return {...a,ExecutionOrder__c:changed?this.changes[a.DeveloperName]:a.ExecutionOrder__c};
        });
    }
    editOrder(e) {
        this.reset();
        const key=e.target.dataset.name;
        const next={...this.changes};
        const raw=e.target.value;
        if(raw!=='' && Number(raw)===Number(this.items.find(a=>a.DeveloperName===key).ExecutionOrder__c)) delete next[key];
        else next[key]=raw===''?'':Number(raw);
        this.changes=next;
        this.dirty=Object.keys(next).length>0;
    }
    async validateOrder() {
        this.reset();
        if(![...this.template.querySelectorAll('.orderRow input')].map(i=>i.reportValidity()).every(Boolean)) return;
        const snapshot=this.changes;
        if(!Object.keys(this.changes).length) { this.error='Change at least one execution order first.'; return; }
        this.busy=true;
        try {
            const rows=this.orderRows;
            for(const row of rows) {
                if(this.changes!==snapshot) return;
                if(Object.prototype.hasOwnProperty.call(snapshot,row.DeveloperName)) {
                    await validateDraft({payload:JSON.stringify(toDraft(row))});
                }
            }
            if(this.changes===snapshot) {
                this.valid=true;
                this.message='Validated sequence · '+rows.sort(byOrder).map(a=>a.DeveloperName).join(' → ');
            }
        } catch(e) { if(this.changes===snapshot) this.error=e.body?.message||e.message; }
        finally { this.busy=false; }
    }
    exportRow(e) {
        if(this.blocked || !this.reviewing) return;
        const row=this.submittedRows.find(a=>a.DeveloperName===e.currentTarget.dataset.name);
        if(row) {
            this.exportXml(row);
            this.exported.add(row.DeveloperName);
            if(this.submittedRows.every(r=>this.exported.has(r.DeveloperName))) this.dirty=false;
        }
    }
    edit(e) {
        if(this.busy) return;
        this.reset();
        this.dirty = true;
        const t = e.target;
        const value = t.type === 'checkbox' ? t.checked : t.name === 'ExecutionOrder__c' ? Number(t.value) : t.value;
        this.draft = {...this.draft,[t.name]:value};
        if (t.name === 'ActionType__c') {
            for (const f of ['ApexClass','Formula','ErrorMessage','ErrorField','FlowName']) this.draft[f+'__c'] = null;
            this.draft.IncludePrior__c = false;
            if (this.isValidation) this.draft.Stage__c = 'VALIDATION';
            else if (this.draft.Stage__c === 'VALIDATION') this.draft.Stage__c = this.draft.Operation__c === 'UNDELETE' ? 'AFTER' : 'BEFORE';
        }
    }
    async validate() {
        this.reset();
        const controls = [...this.template.querySelectorAll('lightning-input, lightning-combobox, lightning-textarea')];
        controls.forEach(c => c.reportValidity());
        const invalid=controls.find(c => c.validity && !c.validity.valid);
        if(invalid) { invalid.focus(); return; }
        const draft = this.draft;
        if (!this.existing && this.items.some(a => a.DeveloperName.toLowerCase() === draft.DeveloperName.toLowerCase())) {
            this.error = 'That developer name already exists.'; return;
        }
        if (/__|_$/.test(draft.DeveloperName)) { this.error='Check underscores in the developer name.'; return; }
        this.busy = true;
        try {
            const message = await validateDraft({payload:JSON.stringify(draft)});
            if (this.draft === draft) { this.message = message; this.valid = true; }
        } catch (e) { this.error = e.body?.message || e.message; }
        finally { this.busy = false; }
    }
    exportXml(draft) {
        const lines = ['<?xml version="1.0" encoding="UTF-8"?>',
            '<CustomMetadata xmlns="http://soap.sforce.com/2006/04/metadata" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">',
            '    <label>'+escapeXml(draft.MasterLabel)+'</label>', '    <protected>false</protected>'];
        for (const f of fields) {
            const type = ['Active__c','IncludePrior__c'].includes(f) ? 'boolean' : f === 'ExecutionOrder__c' ? 'double' : 'string';
            const value = type === 'boolean' ? !!draft[f] : draft[f];
            const element = value == null || value === '' ? '<value xsi:nil="true"/>' :
                '<value xsi:type="xsd:'+type+'">'+escapeXml(value)+'</value>';
            lines.push('    <values><field>'+f+'</field>'+element+'</values>');
        }
        lines.push('</CustomMetadata>');
        const url = URL.createObjectURL(new Blob([lines.join('\n')], {type:'application/octet-stream'}));
        const link = document.createElement('a');
        link.href = url; link.download = 'EchoAction.' + draft.DeveloperName + '.md-meta.xml'; link.click();
        setTimeout(() => URL.revokeObjectURL(url), 1000);
    }
}
