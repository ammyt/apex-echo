import {LightningElement, api} from 'lwc';
import objectLabels from '@salesforce/apex/EchoGetRecords.objectLabels';
import fieldOptions from '@salesforce/apex/EchoGetRecords.fieldOptions';
const byLabel=(a,b)=>a.label.localeCompare(b.label);
const opt=(label,value)=>({label,value});
export default class EchoGetEditor extends LightningElement {
    modes=[opt('All records of this object','OBJECT'),opt('Related to a collection','RELATED')];
    requirements=[opt('All Conditions Are Met (AND)','AND'),opt('Any Condition Is Met (OR)','OR'),opt('Custom Condition Logic Is Met','CUSTOM')];
    sorts=[opt('Not Sorted','none'),opt('Ascending','ASC'),opt('Descending','DESC')];
    bools=[opt('True','true'),opt('False','false')];
    @api elementInfo;
    @api genericTypeMappings;
    ctx={}; inputs=[]; draft={}; objects=[]; src=[]; dst=[]; error=''; validation='';
    @api get builderContext(){return this.ctx;}
    set builderContext(v){this.ctx=v||{};this.refresh();}
    @api get inputVariables(){return this.inputs;}
    set inputVariables(v){this.inputs=v||[];this.refresh();}
    connectedCallback(){
        objectLabels().then(data=>{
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
    catalog={};
    pending=new Set();
    loadFields(apiName){
        if(!apiName||this.catalog[apiName]||this.pending.has(apiName))return;
        this.pending.add(apiName);
        fieldOptions({apiName}).then(data=>{
            this.catalog={...this.catalog,[apiName]:[...data].sort(byLabel)};
            this.refresh();
        }).catch(e=>{this.error=e.body?.message||e.message;}).finally(()=>this.pending.delete(apiName));
    }
    get recordVars(){
        return (this.ctx.variables||[]).filter(v=>v.objectType&&v.isCollection!==true&&v.isCollection!=='true');
    }
    refresh(){
        this.loadFields(this.target);
        this.src=this.related?this.catalog[this.source]||[]:[];
        if(this.related)this.loadFields(this.source);
        this.dst=this.catalog[this.target]||[];
        if(this.config.conditions.some(c=>c.slot)){
            for(const r of this.recordVars)this.loadFields(r.objectType);
        }
        for(const c of this.config.conditions){
            let records=this.dst;
            for(const segment of (c.field||'').split('.').slice(0,-1).slice(0,3)){
                const link=records.find(f=>f.relationship===segment);
                if(!link)break;
                this.loadFields(link.parent);
                records=this.catalog[link.parent]||[];
            }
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
    get target(){return this.val('targetObject');}
    get sourceField(){return this.val('sourceField');}
    get matchField(){return this.val('matchField');}
    get sourceKeys(){return this.src.filter(f=>f.key==='true');}
    get targetKeys(){return this.dst.filter(f=>f.key==='true');}
    get selected(){return (this.val('fields')||'').split(',').map(s=>s.trim()).filter(Boolean);}
    get sorting(){return this.val('sorting')||'none';}
    get sortBy(){return this.val('sortBy')||(this.sorting!=='none' && this.val('scopeMode')==null?'Name':'');}
    get sorted(){return this.sorting!=='none';}
    get maxRows(){return this.val('maxRows');}
    get related(){return this.val('scopeMode')==='RELATED'||(!this.val('scopeMode')&&!!this.resource);}
    get mode(){return this.related?'RELATED':'OBJECT';}
    get heading(){return this.target||'Object';}
    get filters(){return this.dst.filter(f=>f.filterable==='true');}
    get sortable(){return this.dst.filter(f=>f.sortable==='true');}
    fieldChoices(path){
        let fields=this.dst,prefix='',choices=[];
        const parts=(path||'').split('.');
        for(let level=0;level<=3;level++){
            for(const f of fields){
                if(f.filterable==='true')choices.push({...f,value:prefix+f.value,label:prefix+f.label});
                if(f.relationship&&level<3)choices.push(opt(prefix+f.relationship+' → related fields',prefix+f.relationship+'.'));
            }
            if(level>=parts.length-1)break;
            const link=fields.find(f=>f.relationship===parts[level]);
            if(!link)break;
            prefix+=link.relationship+'.';
            fields=this.catalog[link.parent]||[];
        }
        return choices.sort((a,b)=>Number(b.value.startsWith(prefix))-Number(a.value.startsWith(prefix)));
    }
    resources(kind,many){
        const typeOf=f=>['key','text','picklist'].includes(f)?'input':f;
        const want=typeOf(kind);
        const choices=[];
        for(const x of ['variables','formulas','constants'].flatMap(k=>this.ctx[k]||[])){
            const isList=x.isCollection===true||x.isCollection==='true';
            const type=({String:'input',Number:'numeric',Currency:'numeric',Boolean:'boolean',Date:'date',DateTime:'datetime'})[x.dataType];
            if(isList===many && type && (type===want||(!many&&type==='input'))){
                choices.push({...opt(x.name+' · '+x.dataType+(many?' collection':''),x.name),binding:type+(many?'List':'')});
            }
        }
        if(!many)for(const r of this.recordVars){
            for(const f of this.catalog[r.objectType]||[]){
                if(!want||typeOf(f.family)!==want)continue;
                const name=r.name+'.'+f.value;
                choices.push({...opt(name,name),binding:want});
            }
        }
        return choices;
    }
    slotKey(c){return (c.binding||'input')+c.slot;}
    get config(){
        const raw=this.val('criteriaJson');
        if(!raw) return {logic:'AND',conditions:[]};
        try {const v=JSON.parse(raw); if(Array.isArray(v.conditions)&&typeof v.logic==='string')return v;}catch(e){return {broken:true,conditions:[],logic:'AND'};}
        return {broken:true,conditions:[],logic:'AND'};
    }
    get full(){return this.config.conditions.length>=8;}
    get logic(){return this.config.logic;}
    get custom(){return !['AND','OR'].includes(this.logic);}
    get join(){return this.custom?'CUSTOM':this.logic;}
    get unrestricted(){return !this.related&&!this.config.conditions.length;}
    get rows(){
        return this.config.conditions.map((c,i)=>{
            const choices=this.fieldChoices(c.field);
            const f=choices.find(d=>d.value===c.field&&d.family);
            const ops=[opt('Equals','eq'),opt('Does Not Equal','ne')];
            if(f?.family==='text')ops.push(opt('Contains','contains'),opt('Starts With','starts'),opt('Ends With','ends'));
            if(['numeric','date','datetime'].includes(f?.family))ops.push(opt('Less Than','lt'),opt('Less Than or Equal','le'),opt('Greater Than','gt'),opt('Greater Than or Equal','ge'));
            ops.push(opt('In','in'),opt('Not In','notIn'),opt('Is Null','blank'),opt('Is Not Null','filled'));
            const kind=f?.family;
            const many=['in','notIn'].includes(c.op);
            const resources=c.slot?this.resources(kind,many):[];
            const ref=c.slot?String(this.val(this.slotKey(c))||'').replace(/^\{!|\}$/g,''):'';
            return {...c,i,many,single:!many,choices,resources,num:i+1,ops,kind,ref,literal:!c.slot,missing:!f,mode:c.slot?'resource':'literal',
                noValue:['blank','filled'].includes(c.op),bool:kind==='boolean',
                hint:({date:'YYYY-MM-DD',datetime:'YYYY-MM-DD HH:mm:ss UTC',numeric:'Enter a number',picklist:'Picklist API value',key:'Record ID'})[kind]||'Enter a value'};
        });
    }
    store(logic,conditions){
        this.put('criteriaJson',conditions.length||logic!=='AND'?JSON.stringify({logic,conditions}):null);
    }
    add(){
        if(this.full)return;
        this.validation='';
        this.store(this.logic,[...this.config.conditions,{field:'',op:'eq',value:''}]);
    }
    remove(e){
        const i=Number(e.currentTarget.dataset.idx);
        const a=[...this.config.conditions];
        const [c]=a.splice(i,1);
        if(c.slot)this.put(this.slotKey(c),null);
        this.store(!a.length?'AND':this.custom?'':this.logic,a);
        this.validation=a.length&&this.custom?'Re-enter custom logic after renumbering.':'';
    }
    adjust(e){
        this.validation='';
        const i=Number(e.currentTarget.dataset.idx);
        const k=e.currentTarget.name;
        const v=e.detail?.value??e.target.value;
        const a=this.config.conditions.map(c=>({...c})), c=a[i];
        if(k==='ref'){
            const choice=this.rows[i].resources.find(x=>x.value===v);
            if(!choice)return;
            if(this.slotKey(c)!==choice.binding+c.slot)this.put(this.slotKey(c),null);
            c.binding=choice.binding;
            this.put(this.slotKey(c),v,'reference');
        }
        else if(k==='mode'||k==='field'||k==='op'){
            if(c.slot)this.put(this.slotKey(c),null);
            delete c.slot; delete c.binding; c.value='';
            if(k==='field'){c.field=v;c.op='eq';}
            if(k==='op')c.op=v;
            if((k==='mode'&&v==='resource')||['in','notIn'].includes(c.op)) {
                c.slot=[1,2,3,4,5,6,7,8].find(x=>!a.some(y=>y.slot===x));
                delete c.value;
            }
        } else c.value=v;
        this.store(this.logic,a);
        this.refresh();
    }
    setMode(v){
        this.put('scopeMode',v);
        if(v==='OBJECT'){
            for(const k of ['sourceField','matchField','records'])this.put(k,null);
            if(this.target)this.send('generic_type_mapping_changed',{typeName:'T__records',typeValue:this.target});
        } else this.put('matchField','Id');
    }
    change(e){
        this.validation='';
        const k=e.currentTarget.name;
        const v=e.detail?.value??e.target.value;
        if(k==='records'){
            const obj=this.collections.find(r=>r.value===v).objectType;
            this.send('generic_type_mapping_changed',{typeName:'T__records',typeValue:obj});
            this.put(k,v,'reference'); this.put('sourceField','Id');
        } else if(k==='targetObject'){
            if(v===this.target)return;
            const mode=this.mode;
            this.send('generic_type_mapping_changed',{typeName:'U__matches',typeValue:v});
            this.put(k,v); this.setMode(mode);
            for(const c of this.config.conditions)if(c.slot)this.put(this.slotKey(c),null);
            for(const key of ['fields','sorting','sortBy','criteriaJson'])this.put(key,null);
            for(let n=1;n<=8;n++)this.put('input'+n,null);
        } else if(k==='scopeMode')this.setMode(v);
        else if(k==='logic')this.store(v==='CUSTOM'?'':v,this.config.conditions);
        else if(k==='expression')this.store(v.toUpperCase(),this.config.conditions);
        else if(k==='fields')this.put(k,v.join(','));
        else if(k==='maxRows')this.put(k,v===''?null:Number(v),'Number');
        else if(k==='sorting'){
            const previous=this.sortBy;
            this.put(k,v==='none'?null:v);
            this.put('sortBy',v==='none'?null:previous);
        } else this.put(k,v);
        this.refresh();
    }
    validLogic(){
        if(!this.custom)return true;
        const s=this.logic.replace(/\(/g,' ( ').replace(/\)/g,' ) ').trim().split(/\s+/);
        let depth=0, expect=true;
        const used=new Set();
        for(const t of s){
            if(expect&&t==='(')depth++;
            else if(!expect&&t===')'){if(--depth<0)return false;}
            else if(expect&&/^[1-8]$/.test(t)&&Number(t)<=this.rows.length){used.add(t);expect=false;}
            else if(!expect&&['AND','OR'].includes(t))expect=true;
            else return false;
        }
        return !depth&&!expect&&used.size===this.rows.length&&this.logic.length<=120&&s.length<=40;
    }
    @api validate(){
        const errors=[];
        if(!this.target)errors.push('Choose an object.');
        if(this.related&&(!this.source||!this.sourceKeys.some(o=>o.value===this.sourceField)||!this.targetKeys.some(o=>o.value===this.matchField)))errors.push('Choose a collection and both matching fields.');
        if(this.config.broken||this.rows.length>8)errors.push('Recreate the filter settings.');
        if(!this.rows.length&&this.val('criteriaJson'))errors.push('Add a condition or reset the requirements to AND.');
        if(!this.validLogic())errors.push('Use every row number with AND, OR and parentheses.');
        for(const r of this.rows){
            const v=String(r.value??'').trim();
            let ok=!r.missing&&r.ops.some(x=>x.value===r.op);
            if(!r.noValue){
                if(r.slot)ok=ok&&r.resources.some(x=>x.value===r.ref&&x.binding===(r.binding||'input'));
                else {
                    ok=ok&&!!v;
                    if(r.kind==='numeric')ok=ok&&/^-?\d+(\.\d+)?$/.test(v);
                    if(r.kind==='date')ok=ok&&/^\d{4}-\d\d-\d\d$/.test(v);
                    if(r.kind==='datetime')ok=ok&&/^\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\dZ?$/.test(v);
                    if(r.kind==='key')ok=ok&&/^[a-zA-Z0-9]{15}([a-zA-Z0-9]{3})?$/.test(v);
                }
            }
            if(!ok)errors.push('Check the field, operator and value in row '+r.num+'.');
        }
        if(this.sorted&&!this.sortable.some(x=>x.value===this.sortBy))errors.push('Choose a sortable field.');
        if(!this.selected.length||this.selected.some(f=>!this.dst.some(o=>o.value===f)))errors.push('Choose fields to store.');
        if(this.maxRows!=null&&(!Number.isInteger(Number(this.maxRows))||this.maxRows<1||this.maxRows>50000))errors.push('Use a limit from 1 to 50000.');
        this.validation=errors.join(' ');
        return errors.map((errorString,i)=>({key:'error'+i,errorString}));
    }
}
