
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.numeric_std.all;



entity jtag_controller is
  port ( clk   : in std_logic;
         reset : in std_logic;

         avm_read_master_read        : out std_logic;
         avm_read_master_address     : out std_logic_vector(31 downto 0);
         avm_read_master_readdata    : in std_logic_vector(31 downto 0);
         avm_read_master_waitrequest : in std_logic;

         avm_write_master_write       : out std_logic;
         avm_write_master_address     : out std_logic_vector(31 downto 0);
         avm_write_master_data        : out std_logic_vector(31 downto 0);
         avm_write_master_waitrequest : in std_logic;
         write_master_byteenable  : out std_logic_vector(3 downto 0)
			
         );
end jtag_controller;


architecture RTL of jtag_controller is
  type FSM_states is (WAIT_INT, RECEIVE_COMMAND, READ_ADR, READ_VAL, READ_XFER,READ_XFER_1, WRITE_XFER, WRITE_XFER_1);
  signal readOrWrite : std_logic;  
  constant JTAG : std_logic_vector(31 downto 0) := "00000100000000000000000001000000";
  
  signal state : FSM_states;
  
  signal count   : unsigned(3 downto 0);
  signal len     : std_logic_vector(31 downto 0);
  signal address : std_logic_vector(31 downto 0);
  signal byte_read : std_logic_vector(7 downto 0);
  signal rdata  : std_logic_vector(31 downto 0);
 
  
begin


  
  avm_read_master_address <= (address(31 downto 2) & "00") when (state = READ_XFER) else JTAG;
  avm_read_master_read    <= '1' when (state = RECEIVE_COMMAND or state = READ_ADR or state = READ_VAL or state = WRITE_XFER or state = READ_XFER) 
										else '0';
  rdata <= std_logic_vector(shift_right(unsigned(avm_read_master_readdata(31 downto 0)), 8*to_integer(unsigned(address(1 downto 0)))));
  
  avm_write_master_address <= (address(31 downto 2) & "00") when (state = WRITE_XFER_1) else JTAG;
  avm_write_master_write <= '1' when (state = READ_XFER_1 or state = WRITE_XFER_1) else '0';
  avm_write_master_data <= std_logic_vector(shift_left(unsigned("000000000000000000000000" & byte_read),8*to_integer(unsigned(address(1 downto 0))))) when (state = WRITE_XFER_1) else
                           ("000000000000000000000000" & byte_read);
    
  write_master_byteenable <=  "0001" when (state = READ_XFER_1)      else
                              "0001" when (address(1 downto 0) = 00) else
                              "0010" when (address(1 downto 0) = 01) else
                              "0100" when (address(1 downto 0) = 10) else
										"1000";


  
  process(clk,reset, avm_read_master_waitrequest, avm_write_master_waitrequest,
          avm_read_master_readdata, state, readOrwrite, len, address)
  begin
    if (clk'event and clk='1') then
      if (reset = '1') then
        state <= WAIT_INT;
      else
        
        case state is
          when WAIT_INT =>         state <= RECEIVE_COMMAND;
			 
			 when RECEIVE_COMMAND =>  if (avm_read_master_waitrequest = '0' and avm_read_master_readdata(15) = '1') then
												   if (avm_read_master_readdata(0) = '0') then
														readOrwrite <= '0'; -- read from SoC
													else
													   readOrwrite <= '1'; -- write to SoC
													end if;
													state <= READ_ADR;
													count <= "0011"; 
											  end if;
                
          when READ_ADR       =>   if (avm_read_master_waitrequest = '0' and avm_read_master_readdata(15) = '1') then
			                              address <= avm_read_master_readdata(7 downto 0) & address(31 downto 8);
													count <= count - 1;
													if (count = 0) then
													  count <= "0011"; 
													  state <= READ_VAL;
													end if;
	                                end if;	
											  
			 when READ_VAL       =>   if (avm_read_master_waitrequest = '0' and avm_read_master_readdata(15) = '1') then
													 len <= avm_read_master_readdata(7 downto 0) & len(31 downto 8);
												    count <= count - 1;
													if (count = 0) then
													  if (readOrwrite = '0') then
													     state <= READ_XFER;
													  else
													     state <= WRITE_XFER;
													  end if;
													end if;													
			                          end if;
			 
			 when READ_XFER      =>   -- Read a byte from memory
											  if (avm_read_master_waitrequest = '0') then
											     byte_read <= rdata(7 downto 0);
												  state <= READ_XFER_1;
											  end if;
											  
			 when READ_XFER_1    =>   -- and write it to JTAG
			                          if (avm_write_master_waitrequest = '0') then
											     len <= len - 1;
												  address <= address + 1;
  											     state <= READ_XFER;
												  if (len = 1) then -- If we are done, go to RECEIVE_COMMAND
												    state <= RECEIVE_COMMAND;
												  end if;
											  end if;
			 
			 when WRITE_XFER     =>  -- Read a byte from JTAG
			                          if (avm_read_master_waitrequest = '0' and avm_read_master_readdata(15) = '1') then
											     byte_read <= avm_read_master_readdata(7 downto 0);
												  state <= WRITE_XFER_1;
											  end if;
											  
			 when WRITE_XFER_1   =>  -- and write to memory
											  if (avm_write_master_waitrequest = '0') then
											    len <= len - 1;
												 address <= address + 1;
												 state <= WRITE_XFER;
												  if (len = 1) then -- If we are done, go to RECEIVE_COMMAND
												    state <= RECEIVE_COMMAND;
												  end if;
											  end if;
			 
                             
        end case;       
      end if; 
    end if;
  end process;


  
end architecture;

