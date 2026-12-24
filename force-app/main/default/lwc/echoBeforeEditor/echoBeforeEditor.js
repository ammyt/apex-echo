import {LightningElement, api} from 'lwc';
import objectLabels from '@salesforce/apex/EchoGetRecords.objectLabels';
import fieldOptions from '@salesforce/apex/EchoGetRecords.fieldOptions';
const byLabel=(a,b)=>a.label.localeCompare(b.label);
const opt=(label,value)=>({label,value});
export default class EchoBeforeEditor extends LightningElement {
    reading=false;
    @api elementInfo;
    @api genericTypeMappings;
    ctx={}; inputs=[]; draft={}; objects=[]; src=[]; dst=[]; error=''; validation='';
    @api get builderContext(){return this.ctx;}
    set builderContext(v){this.ctx=v||{};this.refresh();}
    @api get inputVariables(){return this.inputs;}
    set inputVariables(v){this.inputs=v||[];this.refresh();}
    connectedCallback(){
        if(this.reading) objectLabels().then(data=>{
            this.objects=Object.entries(data).map(([v,l])=>opt(l+' ('+v+')',v)).sort(byLabel);
        }).catch(e=>{this.error=e.body?.message||e.message;});
        this.refresh();
    }
    get collections(){
        return (this.ctx.variables||[]).filter(v=>v.objectType && (v.isCollection===true||v.isCollection==='true'))
            .map(v=>({...opt(v.name+' · '+v.objectType,v.name),objectType:v.objectType}));
    }
    val(k){return Object.prototype.hasOwnProperty.call(this.draft,k)?this.draft[k]:this.inputs.find(i=>i.name===k)?.value;}
    get executionMode(){return this.val('executionMode') || 'UserMode';}
    changeMode(e){this.put('executionMode',e.detail.value);}
    get resource(){return String(this.val('records')||'').replace(/^\{!|\}$/g,'');}
    get source(){return this.collections.find(r=>r.value===this.resource)?.objectType;}
    get target(){return this.reading?this.val('targetObject'):this.source;}
    get sourceField(){return this.val('sourceField');}
    get matchField(){return this.val('matchField');}
    get sourceKeys(){return this.src.filter(f=>f.key==='true');}
    get targetKeys(){return this.dst.filter(f=>f.key==='true');}
    get options(){return this.reading?this.dst:this.dst.filter(f=>f.editable==='true');}
    get selected(){return (this.val('fields')||'').split(',').map(s=>s.trim()).filter(Boolean);}
    get label(){return this.reading?'Fields to store':'Fields to change on the triggering records';}
    get sorting(){return this.val('sorting')||'none';}
    get maxRows(){return this.val('maxRows');}
    get sorts(){return [opt('No sorting','none'),opt('Name · A to Z','ASC'),opt('Name · Z to A','DESC')];}
    get sortable(){return this.dst.some(f=>f.value==='Name');}
    get showFields(){return !!this.target && this.options.length>0;}
    refresh(){
        for(const [which,apiName] of [['src',this.reading?this.source:null],['dst',this.target]]){
            if(this[which+'Type']===apiName) continue;
            this[which+'Type']=apiName;
            this[which]=[];
            if(!apiName) continue;
            fieldOptions({apiName}).then(data=>{
                if(this[which+'Type']===apiName) this[which]=[...data].sort(byLabel);
            }).catch(e=>{this.error=e.body?.message||e.message;});
        }
    }
    send(suffix,detail){
        this.dispatchEvent(new CustomEvent('configuration_editor_'+suffix,{bubbles:true,composed:true,detail}));
    }
    put(name,value,type='String'){
        const clear=value===null||value==='';
        const old=this.val(name);
        this.draft={...this.draft,[name]:clear?null:value};
        if(clear && old==null) return;
        if(clear) this.send('input_value_deleted',{name});
        else this.send('input_value_changed',{name,newValue:value,newValueDataType:type});
    }
    change(e){
        this.validation='';this.error='';
        const k=e.target.name;
        const v=e.detail.value;
        if(k==='records'){
            const obj=this.collections.find(r=>r.value===v).objectType;
            this.send('generic_type_mapping_changed',{typeName:'T__records',typeValue:obj});
            this.put(k,v,'reference');
            if(this.reading) this.put('sourceField','Id');
            else this.put('fields',null);
        } else if(k==='targetObject'){
            this.send('generic_type_mapping_changed',{typeName:'U__matches',typeValue:v});
            this.put(k,v); this.put('matchField','Id'); this.put('fields',null); this.put('sorting',null);
        } else if(k==='fields') this.put(k,v.join(','));
        else if(k==='maxRows') this.put(k,v===''?null:Number(v),'Number');
        else this.put(k,v==='none'?null:v);
        this.refresh();
    }
    @api validate(){
        const errors=[];
        if(!this.source) errors.push('Select a record collection variable.');
        if(this.reading && (!this.target||!this.sourceKeys.some(o=>o.value===this.sourceField)||!this.targetKeys.some(o=>o.value===this.matchField))) errors.push('Select the object and both matching fields.');
        if(!this.selected.length || this.selected.some(f=>!this.options.some(o=>o.value===f))) errors.push('Choose valid fields.');
        if(this.maxRows!=null && (!Number.isInteger(Number(this.maxRows)) || this.maxRows<1 || this.maxRows>50000)) errors.push('Enter a whole number from 1 to 50000.');
        this.validation=errors.join(' ');
        return errors.map((errorString,i)=>({key:'error'+i,errorString}));
    }
}
