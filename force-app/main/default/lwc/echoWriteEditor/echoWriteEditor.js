import {LightningElement, api} from 'lwc';
export default class EchoWriteEditor extends LightningElement {
    @api inputVariables = [];
    @api builderContext;
    @api genericTypeMappings;
    @api elementInfo;
    draft = {};
    val(key) { return this.draft[key] ?? this.inputVariables?.find(item=>item.name===key)?.value; }
    get executionMode(){return this.val('executionMode') || 'UserMode';}
    changeMode(e){this.put('executionMode',e.detail.value);}
    get resource() { return String(this.val('records')||'').replace(/^\{!|\}$/g,''); }
    get collections() {
        const ctx = this.builderContext || {};
        const choices = new Map();
        const add = (name, type) => {
            if (name && type) choices.set(name,{label:name+' · '+type,value:name,objectType:type});
        };
        for (const v of ctx.variables || []) {
            if (String(v.isCollection)==='true') add(v.name,v.objectType);
        }
        for (const row of ctx.recordLookups || []) {
            if (String(row.getFirstRecordOnly)==='false' && String(row.storeOutputAutomatically)==='true')
                add(row.name,row.object || row.objectType);
        }
        for (const action of ctx.actionCalls || []) {
            if (action.actionName !== 'EchoGetRecords' || String(action.storeOutputAutomatically)!=='true') continue;
            const mapping = action.dataTypeMappings?.find?.(m=>m.typeName==='U__matches');
            if (action.name) add(action.name+'.matches',mapping?.typeValue);
        }
        if (this.resource && !choices.has(this.resource)) {
            const type = this.genericTypeMappings?.find(m=>m.typeName==='T__records')?.typeValue;
            choices.set(this.resource,{label:this.resource+' (saved)',value:this.resource,objectType:type});
        }
        return [...choices.values()];
    }
    send(suffix,detail) {
        this.dispatchEvent(new CustomEvent('configuration_editor_'+suffix,{bubbles:true,composed:true,detail}));
    }
    put(name,newValue,newValueDataType='String') {
        this.draft={...this.draft,[name]:newValue};
        this.send('input_value_changed',{name,newValue,newValueDataType});
    }
    change(e) {
        const row=this.collections.find(v=>v.value===e.detail.value);
        if (!row?.objectType) return;
        this.send('generic_type_mapping_changed',{typeName:'T__records',typeValue:row.objectType});
        this.put('records',row.value,'reference');
    }
    @api validate() {
        return this.resource ? [] : [{key:'records',errorString:'Select a record collection.'}];
    }
}
