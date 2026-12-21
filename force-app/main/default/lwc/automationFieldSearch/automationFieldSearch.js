import { LightningElement, api } from 'lwc';
export default class AutomationFieldSearch extends LightningElement {
    @api label;
    @api name;
    @api value;
    @api options=[];
    @api placeholder='Search fields…';
    open=false; term=''; index=0;
    get display(){return this.open ? this.term : this.options.find(x=>x.value===this.value)?.label || this.value || '';}
    get choices(){
        const q=this.term.toLowerCase().trim();
        return this.options.filter(x=>x.label.toLowerCase().includes(q)).slice(0,60)
            .map((x,i)=>({...x,styleName:i===this.index?'highlight':''}));
    }
    get empty(){return !this.choices.length;}
    begin(){this.term='';this.index=0;this.open=true;}
    end(){this.open=false;}
    search(e){this.term=e.target.value;this.index=0;this.open=true;}
    hold(e){e.preventDefault();}
    pick(e){this.choose(e.currentTarget.dataset.key);}
    choose(value){
        this.open=false;
        this.template.querySelector('input').blur();
        this.dispatchEvent(new CustomEvent('selection',{detail:{value}}));
    }
    keydown(e){
        if(e.key==='Escape'){this.end();this.template.querySelector('input').blur();return;}
        if(!this.open||this.empty)return;
        if(e.key==='Enter'){e.preventDefault();this.choose(this.choices[this.index].value);}
        if(['ArrowUp','ArrowDown'].includes(e.key)){
            e.preventDefault();
            this.index=(this.index+(e.key==='ArrowDown'?1:-1)+this.choices.length)%this.choices.length;
            Promise.resolve().then(()=>this.template.querySelector('.highlight')?.scrollIntoView({block:'nearest'}));
        }
    }
}
