using System; using System.Collections.Generic; using System.IO; using System.Text;
public class ScoreDump {
  byte[] b; bool le;
  int U16(int o){ return le? b[o]|b[o+1]<<8 : b[o]<<8|b[o+1]; }
  int U32(int o){ return le? BitConverter.ToInt32(b,o) : B32(o); }
  int B32(int o){ return b[o]<<24|b[o+1]<<16|b[o+2]<<8|b[o+3]; }
  int B16(int o){ return b[o]<<8|b[o+1]; }
  public List<string> Out=new List<string>();
  static string Hex(byte[] a,int o,int n){ return BitConverter.ToString(a,o,n).Replace("-",""); }
  public ScoreDump(string path){
    b=File.ReadAllBytes(path); le=Encoding.ASCII.GetString(b,0,4)=="XFIR";
    int mm=U32(12+0); // imap at 12
    int mmap=U32(12+8+4);
    int hs=U16(mmap+8), es=U16(mmap+10), cnt=U32(mmap+16);
    int sc=-1, lab=-1;
    for(int i=0;i<cnt;i++){ int e=mmap+8+hs+i*es; if(e+12>b.Length)break; string id=Encoding.ASCII.GetString(b,e,4); if(le){var c=id.ToCharArray();Array.Reverse(c);id=new string(c);} if(id=="VWSC")sc=U32(e+8); if(id=="VWLB")lab=U32(e+8); }
    Out.Add("VWSC at "+sc+" size "+(sc<0?0:U32(sc+4))+", labels at "+lab);
    var labels=new SortedDictionary<int,string>();
    if(lab>0){ int p=lab+8,n=B16(p); int s=p+2+(n+1)*4; for(int i=0;i<n;i++){ int f=B16(p+2+i*4), a=B16(p+4+i*4), z=B16(p+8+i*4); labels[f]=Encoding.ASCII.GetString(b,s+a,Math.Max(0,z-a)); } }
    if(sc<0) return;
    int q=sc+8; Out.Add("head "+Hex(b,q,64));
    int entries=B32(q+12); int tab=q+24; int data=tab+(entries+1)*4;
    // the table position is checked by the header that follows
    int first=data+B32(tab);
    Out.Add("entries "+entries+" first "+first+" "+Hex(b,first,32));
    int total=B32(first), hdr=B32(first+4), frames=B32(first+8), ver=B16(first+12), rec=B16(first+14), chans=B16(first+16);
    Out.Add("total "+total+" hdr "+hdr+" frames "+frames+" ver "+ver+" rec "+rec+" chans "+chans);
    var st=new byte[rec*chans+64]; int o=first+hdr, end=first+total, fr=0; string last="";
    while(o<end){ int len=B16(o), fe=o+len; if(len<2)break; int x=o+2; fr++; var src=new List<string>();
      while(x+4<=fe){ int cs=B16(x), co=B16(x+2); x+=4; if(co+cs<=st.Length) Buffer.BlockCopy(b,x,st,co,cs); if(co<rec*6) src.Add("@"+x+":"+co+"+"+cs+"="+Hex(b,x,Math.Min(cs,rec*6-co))); x+=cs; }
      o=fe; string l; labels.TryGetValue(fr,out l);
      string m=""; for(int c=1;c<6;c++) m+=" ["+c+"]"+Hex(st,c*rec,24);
      if(l!=null||m!=last) { Out.Add("frame "+fr+(l!=null?" <"+l+">":"")+m); foreach(var z in src) Out.Add("      "+z); } last=m; }
    Out.Add("frames read "+fr);
  }
}